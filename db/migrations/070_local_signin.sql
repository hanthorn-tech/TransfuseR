-- Local sign-in. Used when no external OIDC provider is configured (OIDC_ISSUER is empty).
-- Passwords are hashed in the database with pgcrypto (bcrypt, cost 12). The credential tables have no grants for any
-- application role: they are reached only through the functions below, so no query can read a hash.
create extension if not exists pgcrypto with schema public;

create table transfuser.user_credential (
  user_id uuid primary key references transfuser.app_user (id) on delete cascade,
  password_hash text not null,
  password_changed_at timestamptz not null default now(),
  must_change boolean not null default false,
  failed_attempts integer not null default 0,
  locked_until timestamptz
);
create table transfuser.user_password_history (
  id bigserial primary key,
  user_id uuid not null references transfuser.app_user (id) on delete cascade,
  password_hash text not null,
  created_at timestamptz not null default now()
);
create index user_password_history_user on transfuser.user_password_history (user_id, id desc);
alter table transfuser.user_credential enable row level security;
alter table transfuser.user_password_history enable row level security;
revoke all on transfuser.user_credential, transfuser.user_password_history from public, transfuser_app, transfuser_report;

-- The password rules: at least 12 characters with an upper-case letter, a lower-case letter, a number and a symbol.
-- Not one of the last 3 passwords. Changed at least every 360 days. Returns null when the password is acceptable.
create function transfuser.password_problem(p text) returns text language sql immutable as $$
  select case
    when p is null or length(p) < 12 then 'at least 12 characters'
    when p !~ '[A-Z]' then 'an upper-case letter'
    when p !~ '[a-z]' then 'a lower-case letter'
    when p !~ '[0-9]' then 'a number'
    when p !~ '[^A-Za-z0-9]' then 'a symbol'
    else null end
$$;

-- Store a password (no permission check: owner only). p_check is false only for demo accounts, which share one simple password.
create function transfuser.local_store_password(p_user uuid, p_password text, p_temporary boolean, p_check boolean default true) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_problem text;
  v_hash text;
begin
  if p_check then
    v_problem := transfuser.password_problem(p_password);
    if v_problem is not null then
      raise exception 'The password needs %.', v_problem using errcode = '22023';
    end if;
    if exists (select 1 from (select h.password_hash from transfuser.user_password_history h where h.user_id = p_user order by h.id desc limit 3) x
               where x.password_hash = public.crypt(p_password, x.password_hash)) then
      raise exception 'The password must not be one of the last 3 passwords.' using errcode = '22023';
    end if;
  end if;
  v_hash := public.crypt(p_password, public.gen_salt('bf', 12));
  insert into transfuser.user_credential (user_id, password_hash, password_changed_at, must_change)
    values (p_user, v_hash, now(), p_temporary)
    on conflict (user_id) do update set password_hash = excluded.password_hash, password_changed_at = now(),
      must_change = excluded.must_change, failed_attempts = 0, locked_until = null;
  insert into transfuser.user_password_history (user_id, password_hash) values (p_user, v_hash);
  delete from transfuser.user_password_history where user_id = p_user
    and id not in (select h.id from transfuser.user_password_history h where h.user_id = p_user order by h.id desc limit 3);
end $$;
revoke execute on function transfuser.local_store_password(uuid, text, boolean, boolean) from public;

-- Set a password for a user. Allowed for an Admin, and for the Agency or Hospital Admin of a user they may act on.
-- A temporary password must be changed at the next sign-in. A demo account has no rules and no expiry.
create function transfuser.local_set_password(p_user uuid, p_password text, p_temporary boolean default true) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_demo boolean;
begin
  if transfuser.current_user_id() is null or not transfuser.can_act_on_user(p_user) then
    raise exception 'Not allowed' using errcode = '42501';
  end if;
  select is_demo into v_demo from transfuser.app_user where id = p_user;
  if v_demo is null then raise exception 'No such user' using errcode = '22023'; end if;
  perform transfuser.local_store_password(p_user, p_password, p_temporary and not v_demo, not v_demo);
end $$;
revoke execute on function transfuser.local_set_password(uuid, text, boolean) from public;
grant execute on function transfuser.local_set_password(uuid, text, boolean) to transfuser_app;

-- The person must choose a new password at their next sign-in.
create function transfuser.local_force_change(p_user uuid) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if transfuser.current_user_id() is null or not transfuser.can_act_on_user(p_user) then
    raise exception 'Not allowed' using errcode = '42501';
  end if;
  update transfuser.user_credential set must_change = true where user_id = p_user;
  if not found then raise exception 'This user has no sign-in account yet.' using errcode = '22023'; end if;
end $$;
revoke execute on function transfuser.local_force_change(uuid) from public;
grant execute on function transfuser.local_force_change(uuid) to transfuser_app;

-- Who has a password, and who must change it. Limited to the users the caller may see.
create function transfuser.local_account_status() returns table (user_id uuid, must_change boolean, expired boolean)
language sql stable security definer set search_path = public, pg_temp as $$
  select c.user_id, c.must_change, c.password_changed_at < now() - interval '360 days'
  from transfuser.user_credential c
  where transfuser.current_user_id() is not null
    and (c.user_id = transfuser.current_user_id() or transfuser.is_admin() or transfuser.can_manage_user(c.user_id))
$$;
revoke execute on function transfuser.local_account_status() from public;
grant execute on function transfuser.local_account_status() to transfuser_app;

-- Sign in. Called before anyone is signed in. status: ok, change_required, locked or invalid.
-- Five wrong passwords lock the account for 15 minutes. An unknown username costs the same time as a wrong password.
create function transfuser.local_login(p_username text, p_password text) returns table (user_id uuid, status text)
language plpgsql security definer set search_path = public, pg_temp as $$
#variable_conflict use_column
declare
  v_user uuid; v_active boolean; v_hash text; v_must boolean; v_changed timestamptz; v_failed integer; v_locked timestamptz;
begin
  select u.id, u.active, c.password_hash, c.must_change, c.password_changed_at, c.failed_attempts, c.locked_until
    into v_user, v_active, v_hash, v_must, v_changed, v_failed, v_locked
  from transfuser.app_user u join transfuser.user_credential c on c.user_id = u.id
  where lower(u.username) = lower(p_username) for update of c;
  if v_user is null then
    perform public.crypt(p_password, public.gen_salt('bf', 12));
    return query select null::uuid, 'invalid'::text; return;
  end if;
  if v_locked is not null and v_locked > now() then
    return query select null::uuid, 'locked'::text; return;
  end if;
  if v_active and public.crypt(p_password, v_hash) = v_hash then
    update transfuser.user_credential set failed_attempts = 0, locked_until = null where user_id = v_user;
    if v_must or v_changed < now() - interval '360 days' then
      return query select null::uuid, 'change_required'::text;
    else
      -- Only a completed sign-in counts as "has signed in".
      update transfuser.app_user set last_login_at = now(), oidc_subject = coalesce(oidc_subject, 'local:' || id::text) where id = v_user;
      return query select v_user, 'ok'::text;
    end if;
    return;
  end if;
  perform public.crypt(p_password, v_hash);
  if v_failed + 1 >= 5 then
    update transfuser.user_credential set failed_attempts = 0, locked_until = now() + interval '15 minutes' where user_id = v_user;
    return query select null::uuid, 'locked'::text;
  else
    update transfuser.user_credential set failed_attempts = v_failed + 1 where user_id = v_user;
    return query select null::uuid, 'invalid'::text;
  end if;
end $$;
revoke execute on function transfuser.local_login(text, text) from public;
grant execute on function transfuser.local_login(text, text) to transfuser_app;

-- Choose a new password by giving the current one. Used for the forced change and for a change by the person themselves.
-- Counts wrong current passwords like a sign-in. Returns ok, locked or invalid. A password that breaks the rules raises an error.
create function transfuser.local_change_password(p_username text, p_old text, p_new text) returns text
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_user uuid; v_active boolean; v_hash text; v_failed integer; v_locked timestamptz; v_demo boolean;
begin
  select u.id, u.active, c.password_hash, c.failed_attempts, c.locked_until, u.is_demo
    into v_user, v_active, v_hash, v_failed, v_locked, v_demo
  from transfuser.app_user u join transfuser.user_credential c on c.user_id = u.id
  where lower(u.username) = lower(p_username) for update of c;
  if v_user is null then
    perform public.crypt(p_old, public.gen_salt('bf', 12));
    return 'invalid';
  end if;
  if v_locked is not null and v_locked > now() then return 'locked'; end if;
  if not v_active or public.crypt(p_old, v_hash) <> v_hash then
    if v_failed + 1 >= 5 then
      update transfuser.user_credential set failed_attempts = 0, locked_until = now() + interval '15 minutes' where user_id = v_user;
      return 'locked';
    end if;
    update transfuser.user_credential set failed_attempts = v_failed + 1 where user_id = v_user;
    return 'invalid';
  end if;
  if v_demo then raise exception 'The demo has no password tools: every demo account uses the shared demo password.' using errcode = '42501'; end if;
  perform transfuser.local_store_password(v_user, p_new, false, true);
  return 'ok';
end $$;
revoke execute on function transfuser.local_change_password(text, text, text) from public;
grant execute on function transfuser.local_change_password(text, text, text) to transfuser_app;

-- Owner only (no grant for the application): the first administrator and the demo accounts, made by the scripts.
create function transfuser.local_bootstrap_admin(p_username text, p_password text) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id uuid;
begin
  select id into v_id from transfuser.app_user where lower(username) = lower(p_username);
  if v_id is null then
    insert into transfuser.app_user (username, first_name, last_name, display_name)
      values (lower(p_username), 'System', 'Administrator', 'System Administrator') returning id into v_id;
  end if;
  insert into transfuser.user_grant (user_id, role) values (v_id, 'admin') on conflict do nothing;
  perform transfuser.local_store_password(v_id, p_password, true, true);
end $$;
revoke execute on function transfuser.local_bootstrap_admin(text, text) from public;

create function transfuser.local_set_demo_passwords(p_password text) returns integer
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id uuid; v_n integer := 0;
begin
  for v_id in select id from transfuser.app_user where is_demo loop
    perform transfuser.local_store_password(v_id, p_password, false, false);
    v_n := v_n + 1;
  end loop;
  return v_n;
end $$;
revoke execute on function transfuser.local_set_demo_passwords(text) from public;
