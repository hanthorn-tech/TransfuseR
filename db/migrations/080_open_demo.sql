-- The demo without a password (DEMO_NO_PASSWORD=1): pick an account from a list, and put the demo data back at every log out.
-- Nothing here can reach a real account or a real record: every function below looks only at rows with is_demo = true.

-- The demo accounts that can be opened without a password. An account with the Admin role is never one of them.
create function transfuser.demo_accounts() returns table (user_id uuid, username text, role text, places text)
language sql stable security definer set search_path = pg_temp as $$
  select u.id, u.username, min(g.role), string_agg(distinct coalesce(a.name, f.name), ', ')
  from transfuser.app_user u
  join transfuser.user_grant g on g.user_id = u.id
  left join transfuser.agency a on a.id = g.agency_id
  left join transfuser.facility f on f.id = g.facility_id
  where u.is_demo and u.active
  group by u.id, u.username
  having not bool_or(g.role = 'admin') and count(distinct g.role) = 1
$$;
revoke execute on function transfuser.demo_accounts() from public;
grant execute on function transfuser.demo_accounts() to transfuser_app;

-- Sign in to one of them. Null for any other username. The web application calls it only when DEMO_NO_PASSWORD=1.
create function transfuser.demo_login(p_username text) returns uuid
language plpgsql security definer set search_path = pg_temp as $$
declare
  v_id uuid;
begin
  select d.user_id into v_id from transfuser.demo_accounts() d where d.username = p_username;
  if v_id is not null then
    update transfuser.app_user set last_login_at = now(), oidc_subject = coalesce(oidc_subject, 'local:' || id::text) where id = v_id;
  end if;
  return v_id;
end $$;
revoke execute on function transfuser.demo_login(text) from public;
grant execute on function transfuser.demo_login(text) to transfuser_app;

-- Every table that holds demo rows.
create function transfuser.demo_tables() returns setof regclass language sql stable set search_path = pg_temp as $$
  select c.oid::regclass from pg_catalog.pg_class c
  join pg_catalog.pg_namespace n on n.oid = c.relnamespace
  join pg_catalog.pg_attribute t on t.attrelid = c.oid and t.attname = 'is_demo' and not t.attisdropped
  where n.nspname in ('transfuser', 'transfuser_phi') and c.relkind = 'r' order by c.oid
$$;
revoke execute on function transfuser.demo_tables() from public;

-- Keep a copy of the demo rows as they are now. Owner only: db/demo/load.sh calls it once the demo data is loaded.
create function transfuser.demo_snapshot() returns integer
language plpgsql security definer set search_path = pg_temp as $$
declare
  t regclass; v_n integer := 0;
begin
  drop schema if exists transfuser_demo cascade;
  create schema transfuser_demo;
  for t in select transfuser.demo_tables() loop
    execute format('create table transfuser_demo.%I as select * from %s where is_demo', replace(t::text, '.', '__'), t);
    v_n := v_n + 1;
  end loop;
  return v_n;
end $$;
revoke execute on function transfuser.demo_snapshot() from public;

-- Put the demo rows back as they were in that copy. Only a signed-in demo user can ask for it. The rows keep their ids, so other people
-- in the demo stay signed in, but what they entered is gone too. Passwords and lockouts are left as they are.
-- False when there is no copy. Needs an owner that may set session_replication_role (a superuser, as in the db container): the
-- triggers would otherwise stamp and log every row, and the rows go back in the state they were in.
create function transfuser.demo_reset() returns boolean
language plpgsql security definer set search_path = pg_temp as $$
declare
  t regclass; v_copy text; v_cols text;
begin
  if not transfuser.is_demo_user() then raise exception 'Not allowed' using errcode = '42501'; end if;
  if to_regnamespace('transfuser_demo') is null then return false; end if;
  perform pg_advisory_xact_lock(hashtext('transfuser.demo_reset'));
  -- Writers wait until the reset is done, so no half-written record is left without its parent. Readers do not wait.
  for t in select transfuser.demo_tables() loop execute format('lock table %s in share row exclusive mode', t); end loop;
  perform set_config('session_replication_role', 'replica', true);
  for t in select transfuser.demo_tables() loop
    execute format('delete from %s where is_demo', t);
    v_copy := format('transfuser_demo.%I', replace(t::text, '.', '__'));
    if to_regclass(v_copy) is null then continue; end if;
    -- Only the columns that both have: a later version may add or drop one.
    select string_agg(format('%I', a.attname), ', ') into v_cols
    from pg_catalog.pg_attribute a join pg_catalog.pg_attribute b on b.attrelid = to_regclass(v_copy) and b.attname = a.attname and not b.attisdropped
    where a.attrelid = t and a.attnum > 0 and not a.attisdropped and a.attgenerated = '';
    execute format('insert into %s (%s) select %s from %s where is_demo', t, v_cols, v_cols, v_copy);
  end loop;
  -- What belongs to accounts that were added since.
  delete from transfuser.user_credential c where not exists (select 1 from transfuser.app_user u where u.id = c.user_id);
  delete from transfuser.user_password_history h where not exists (select 1 from transfuser.app_user u where u.id = h.user_id);
  delete from transfuser.report_token r where not exists (select 1 from transfuser.app_user u where u.id = r.user_id);
  perform set_config('session_replication_role', 'origin', true);
  return true;
end $$;
revoke execute on function transfuser.demo_reset() from public;
grant execute on function transfuser.demo_reset() to transfuser_app;
