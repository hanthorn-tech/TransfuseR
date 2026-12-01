-- Does this database hold demo accounts? The sign-in page, which nobody has signed in to yet, uses it to show the proof-of-concept notice.
-- It answers yes or no only; it reveals nothing about the accounts.
create function transfuser.demo_loaded() returns boolean language sql stable security definer set search_path = pg_temp as $$
  select exists (select 1 from transfuser.app_user where is_demo)
$$;
grant execute on function transfuser.demo_loaded() to transfuser_app;
