-- Service area figures for a new monthly or annual report come from the agency's most recent SUBMITTED report, monthly or
-- annual: the one whose period ends last, no later than the end of the new report's period, and not the report itself.
-- A draft is never a source. When a monthly and an annual report end on the same day (December), the annual one is used.

create function transfuser.latest_service_area(p_agency uuid, p_year integer, p_month integer default null) returns jsonb
language sql stable as $$
  with r as (
    select 'monthly'::text as kind, m.report_year as y, m.report_month as mo,
           (make_date(m.report_year, m.report_month, 1) + interval '1 month' - interval '1 day')::date as period_end,
           m.service_area_size as size, m.service_area_population as population
      from transfuser.agency_monthly_report m
     where m.agency_id = p_agency and m.status = 'submitted'
    union all
    select 'annual', s.stat_year, null::integer, make_date(s.stat_year, 12, 31), s.service_area_size, s.service_area_population
      from transfuser.agency_annual_statistic s
     where s.agency_id = p_agency and s.status = 'submitted')
  select jsonb_build_object('size', size, 'population', population, 'kind', kind, 'year', y, 'month', mo)
    from r
   where (size is not null or population is not null)
     and period_end <= case when p_month is null then make_date(p_year, 12, 31)
                            else (make_date(p_year, p_month, 1) + interval '1 month' - interval '1 day')::date end
     and not (case when p_month is null then kind = 'annual' and y = p_year
                   else kind = 'monthly' and y = p_year and mo = p_month end)
   order by period_end desc, (kind = 'annual') desc
   limit 1
$$;
comment on function transfuser.latest_service_area(uuid, integer, integer) is
  'Service area figures of the most recent submitted monthly or annual report up to a period (month null = an annual report)';

-- The monthly carry-over takes its service area figures from the same rule.
create or replace function transfuser.monthly_carry_over(p_agency uuid, p_year integer, p_month integer) returns jsonb
language sql stable as $$
  with prev as (
    select m.id, m.report_year as y, m.report_month as mo from transfuser.agency_monthly_report m
    where m.agency_id = p_agency and m.report_year = case when p_month = 1 then p_year - 1 else p_year end
      and m.report_month = case when p_month = 1 then 12 else p_month - 1 end),
  used as (
    select x ->> 'product_category' as category, nullif(x ->> 'supplier_id', '')::uuid as supplier_id, (x ->> 'units')::int as n
    from prev, jsonb_array_elements(transfuser.monthly_calculated(p_agency, prev.y, prev.mo) -> 'by_product_supplier') x)
  select jsonb_build_object('previous_report', exists (select 1 from prev),
    'service_area', transfuser.latest_service_area(p_agency, p_year, p_month),
    'rows', coalesce((
    select jsonb_agg(jsonb_build_object('product_category', i.product_category, 'supplier_id', i.supplier_id,
      'expected', greatest(0, coalesce(i.units_on_hand, 0) + coalesce(i.units_received, 0) - coalesce(u.n, 0)
                             - coalesce(i.units_returned, 0) - coalesce(i.units_expired, 0) - coalesce(i.units_wasted, 0))))
    from prev join transfuser.agency_monthly_inventory i on i.monthly_id = prev.id
    -- Units given count against the row of their supplier; a row without a supplier takes the units of every
    -- supplier that has no row of its own for that product.
    left join lateral (
      select sum(x.n)::int as n from used x
      where x.category = i.product_category
        and (x.supplier_id = i.supplier_id
          or (i.supplier_id is null and not exists (select 1 from transfuser.agency_monthly_inventory j
                where j.monthly_id = prev.id and j.product_category = i.product_category and j.supplier_id = x.supplier_id)))) u on true), '[]'::jsonb))
$$;

-- Figures are passed on to later drafts only once the report that holds them is submitted.
create or replace function transfuser.service_area_forward() returns trigger language plpgsql security definer set search_path = pg_temp as $$
begin
  if new.status is distinct from 'submitted' or (new.service_area_size is null and new.service_area_population is null) then return null; end if;
  update transfuser.agency_monthly_report m
     set service_area_size = new.service_area_size, service_area_population = new.service_area_population
   where m.agency_id = new.agency_id and (m.report_year, m.report_month) > (new.report_year, new.report_month)
     and m.status = 'draft' and m.service_area_size is null and m.service_area_population is null and m.is_demo = new.is_demo;
  return null;
end $$;
drop trigger service_area_forward on transfuser.agency_monthly_report;
create trigger service_area_forward after insert or update of service_area_size, service_area_population, status on transfuser.agency_monthly_report
  for each row when (pg_trigger_depth() = 0) execute function transfuser.service_area_forward();
