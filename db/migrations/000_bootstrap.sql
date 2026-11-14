-- Schemas, database roles and the trigger functions that the generated schema uses.

create schema transfuser;
create schema transfuser_phi;

do $$
begin
  if not exists (select from pg_roles where rolname = 'transfuser_app') then create role transfuser_app login; end if;
  if not exists (select from pg_roles where rolname = 'transfuser_report') then create role transfuser_report login; end if;
end $$;

grant usage on schema transfuser to transfuser_app, transfuser_report;
grant usage on schema transfuser_phi to transfuser_app;

create table transfuser.schema_migration (filename text primary key, applied_at timestamptz not null default now());

-- The application sets app.user_id for each transaction. Every permission check reads it here.
create function transfuser.current_user_id() returns uuid language sql stable as $$
  select nullif(current_setting('app.user_id', true), '')::uuid
$$;

-- created/updated stamps on every data table.
create function transfuser.stamp() returns trigger language plpgsql as $$
begin
  if tg_op = 'INSERT' then
    new.created_at := now();
    new.created_by := coalesce(transfuser.current_user_id(), new.created_by);
  else
    new.created_at := old.created_at;
    new.created_by := old.created_by;
    new.is_demo := old.is_demo;
  end if;
  new.updated_at := now();
  new.updated_by := coalesce(transfuser.current_user_id(), new.updated_by);
  return new;
end $$;

-- A record made by a demo account is a demo record, whatever the form sent; a real account can never make one.
-- Without a signed-in user (the demo loader, the importer run from the command line) the value given is kept.
create function transfuser.set_demo() returns trigger language plpgsql as $$
begin
  if transfuser.current_user_id() is not null then new.is_demo := transfuser.is_demo_user(); end if;
  return new;
end $$;

-- A row created under a demo parent is demo too, so one purge removes everything made during a demo.
create function transfuser.inherit_demo() returns trigger language plpgsql security definer set search_path = pg_temp as $$
declare
  v_parent uuid := (to_jsonb(new) ->> tg_argv[1])::uuid;
  v_demo boolean;
begin
  if v_parent is not null then
    execute format('select is_demo from %s where id = $1', tg_argv[0]) into v_demo using v_parent;
    new.is_demo := new.is_demo or coalesce(v_demo, false);
  end if;
  return new;
end $$;

-- Coded columns must hold a code from their choice set. Arguments are pairs: column, set.
create function transfuser.check_choices() returns trigger language plpgsql security definer set search_path = pg_temp as $$
declare
  v_row jsonb := to_jsonb(new);
  v_val jsonb;
  v_code text;
  i int := 0;
begin
  while i < tg_nargs loop
    v_val := v_row -> tg_argv[i];
    if v_val is not null and jsonb_typeof(v_val) <> 'null' then
      for v_code in select case when jsonb_typeof(v_val) = 'array' then x #>> '{}' else v_val #>> '{}' end
                    from jsonb_array_elements(case when jsonb_typeof(v_val) = 'array' then v_val else jsonb_build_array(v_val) end) x
      loop
        if not exists (select 1 from transfuser.choice_option o where o.set_code = tg_argv[i + 1] and o.code = v_code) then
          raise exception 'Value "%" is not in the list for %.%', v_code, tg_table_name, tg_argv[i]
            using errcode = '23514';
        end if;
      end loop;
    end if;
    i := i + 2;
  end loop;
  return new;
end $$;
