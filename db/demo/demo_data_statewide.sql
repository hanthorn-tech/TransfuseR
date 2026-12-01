-- Demo data, statewide: fictional Georgia agencies, hospitals, blood suppliers and patients, 1 October 2024 to 31 October 2026.
-- Everything created here is flagged is_demo and named DEMO, and is removed by db/demo/purge.sh.
-- Values are random and obviously fake. No real agency, hospital, supplier or patient is represented. The ZIP codes and town names are
-- real Georgia places (the scene map needs real ZIP codes); everything placed there is demo. Run by db/demo/load.sh (inside one transaction).
-- The Henry County set of the first release is kept in db/demo/demo_data_henry.sql (DEMO_SET=henry).
select setseed(0.42);

create function pg_temp.pick(p_set text, p_like text default '%') returns text language sql volatile as $$
  select coalesce(
    (select code from transfuser.choice_option where set_code = p_set and active and label ilike p_like order by random() limit 1),
    (select code from transfuser.choice_option where set_code = p_set and active order by random() limit 1))
$$;
create function pg_temp.chance(p numeric) returns boolean language sql volatile as $$ select random() < p $$;
create function pg_temp.between(lo int, hi int) returns int language sql volatile as $$ select lo + floor(random() * (hi - lo + 1))::int $$;
-- one of the values, in proportion to the weights
create function pg_temp.wpick(a text[], w numeric[]) returns text language plpgsql volatile as $$
declare t numeric := 0; r numeric; i int;
begin
  for i in 1 .. array_length(a, 1) loop t := t + w[i]; end loop;
  r := random() * t; t := 0;
  for i in 1 .. array_length(a, 1) loop t := t + w[i]; if r <= t then return a[i]; end if; end loop;
  return a[array_length(a, 1)];
end $$;
-- hour of the day of a call: busiest in the evening
create function pg_temp.hod() returns int language plpgsql volatile as $$
declare w int[] := array[4,3,3,2,2,2,2,3,3,3,3,4,4,4,4,5,6,7,8,8,8,8,7,6]; t int := 0; r numeric; i int;
begin
  for i in 1 .. 24 loop t := t + w[i]; end loop;
  r := random() * t; t := 0;
  for i in 1 .. 24 loop t := t + w[i]; if r <= t then return i - 1; end if; end loop;
  return 23;
end $$;

-- Where the scene ZIP codes are: each agency's patients come from the ZIP codes around its station (weight = how often).
create temporary table demo_place (agency text, zip text, city text, county text, w numeric) on commit drop;
insert into demo_place values
  ('DEMO-005', '30012', 'Conyers', 'Rockdale', 0.49),
  ('DEMO-002', '30014', 'Covington', 'Newton', 0.41),
  ('DEMO-004', '30030', 'Decatur', 'DeKalb', 0.63),
  ('DEMO-004', '30033', 'Decatur', 'DeKalb', 0.62),
  ('DEMO-004', '30034', 'Decatur', 'DeKalb', 0.54),
  ('DEMO-005', '30041', 'Cumming', 'Forsyth', 0.46),
  ('DEMO-005', '30046', 'Lawrenceville', 'Gwinnett', 3.0),
  ('DEMO-005', '30058', 'Lithonia', 'DeKalb', 0.49),
  ('DEMO-004', '30060', 'Marietta', 'Cobb', 0.6),
  ('DEMO-004', '30067', 'Marietta', 'Cobb', 0.61),
  ('DEMO-004', '30076', 'Roswell', 'Fulton', 0.46),
  ('DEMO-005', '30078', 'Snellville', 'Gwinnett', 0.71),
  ('DEMO-004', '30080', 'Smyrna', null, 0.7),
  ('DEMO-004', '30084', 'Tucker', 'DeKalb', 0.53),
  ('DEMO-005', '30092', 'Norcross', 'Gwinnett', 0.53),
  ('DEMO-005', '30096', 'Duluth', 'Gwinnett', 0.64),
  ('DEMO-005', '30097', 'Johns Creek', 'Fulton', 0.6),
  ('DEMO-004', '30106', 'Austell', 'Cobb', 0.59),
  ('DEMO-013', '30110', 'Bremen', 'Haralson', 0.31),
  ('DEMO-004', '30115', 'Canton', 'Cherokee', 0.35),
  ('DEMO-004', '30117', 'Carrollton', 'Carroll', 0.27),
  ('DEMO-013', '30120', 'Cartersville', 'Bartow', 0.46),
  ('DEMO-013', '30125', 'Cedartown', 'Polk', 0.47),
  ('DEMO-004', '30134', 'Douglasville', null, 0.45),
  ('DEMO-004', '30135', 'Douglasville', null, 0.46),
  ('DEMO-004', '30141', 'Hiram', 'Paulding', 0.45),
  ('DEMO-014', '30143', 'Jasper', 'Pickens', 0.3),
  ('DEMO-013', '30161', 'Rome', 'Floyd', 3.0),
  ('DEMO-013', '30165', 'Rome', 'Floyd', 0.64),
  ('DEMO-004', '30180', 'Villa Rica', 'Carroll', 0.36),
  ('DEMO-001', '30214', 'Fayetteville', 'Fayette', 0.47),
  ('DEMO-002', '30224', 'City of Griffin', null, 0.49),
  ('DEMO-002', '30233', 'Jackson', 'Butts', 3.0),
  ('DEMO-009', '30240', 'City of LaGrange', null, 0.28),
  ('DEMO-001', '30253', 'McDonough', 'Henry', 3.0),
  ('DEMO-004', '30265', 'Newnan', 'Coweta', 0.34),
  ('DEMO-001', '30274', 'Riverdale', null, 0.52),
  ('DEMO-001', '30281', 'Stockbridge', 'Henry', 0.68),
  ('DEMO-002', '30286', 'Thomaston', 'Upson', 0.31),
  ('DEMO-004', '30291', '333305', null, 0.49),
  ('DEMO-004', '30303', 'Atlanta', 'Fulton', 0.78),
  ('DEMO-004', '30306', 'Atlanta', 'Fulton', 0.74),
  ('DEMO-004', '30308', 'Atlanta', 'Fulton', 0.78),
  ('DEMO-004', '30309', 'Atlanta', 'Fulton', 0.81),
  ('DEMO-004', '30313', 'Atlanta', 'Fulton', 0.82),
  ('DEMO-004', '30318', 'Atlanta', 'Fulton', 3.0),
  ('DEMO-004', '30322', 'Atlanta', 'Fulton', 0.69),
  ('DEMO-004', '30329', 'Atlanta', 'Fulton', 0.67),
  ('DEMO-004', '30338', 'Atlanta', 'Fulton', 0.55),
  ('DEMO-004', '30342', 'Atlanta', 'Fulton', 0.67),
  ('DEMO-004', '30344', 'East Point', 'Fulton', 0.66),
  ('DEMO-004', '30349', 'College Park', null, 0.55),
  ('DEMO-007', '30401', 'Swainsboro', 'Emanuel', 0.2),
  ('DEMO-011', '30417', 'Claxton', 'Evans', 0.24),
  ('DEMO-007', '30434', 'Louisville', 'Jefferson', 0.3),
  ('DEMO-011', '30439', 'Metter', 'Candler', 0.2),
  ('DEMO-007', '30442', 'Millen', 'Jenkins', 0.27),
  ('DEMO-011', '30453', 'Reidsville', 'Tattnall', 0.21),
  ('DEMO-011', '30458', 'Statesboro', 'Bulloch', 0.24),
  ('DEMO-007', '30467', 'Sylvania', 'Screven', 0.23),
  ('DEMO-014', '30501', 'Gainesville', 'Hall', 3.0),
  ('DEMO-014', '30512', 'Blairsville', 'Union', 0.29),
  ('DEMO-014', '30513', 'Blue Ridge', 'Fannin', 0.26),
  ('DEMO-014', '30517', 'Braselton', null, 0.54),
  ('DEMO-014', '30525', 'Clayton', 'Rabun', 0.24),
  ('DEMO-006', '30529', 'Commerce', 'Jackson', 0.48),
  ('DEMO-014', '30533', 'Dahlonega', 'Lumpkin', 0.43),
  ('DEMO-014', '30535', 'Demorest', 'Habersham', 0.41),
  ('DEMO-013', '30540', '331619', null, 0.24),
  ('DEMO-014', '30546', 'Hiawassee', 'Towns', 0.27),
  ('DEMO-006', '30553', 'Lavonia', 'Franklin', 0.31),
  ('DEMO-014', '30577', 'Toccoa', 'Stephens', 0.33),
  ('DEMO-006', '30601', 'Athens', 'Clarke', 3.0),
  ('DEMO-006', '30606', 'Athens', 'Clarke', 0.71),
  ('DEMO-006', '30635', 'Elberton', 'Elbert', 0.32),
  ('DEMO-006', '30642', 'Greensboro', 'Greene', 0.32),
  ('DEMO-006', '30650', 'Madison', 'Morgan', 0.35),
  ('DEMO-005', '30655', 'Monroe', 'Walton', 0.43),
  ('DEMO-006', '30673', 'Washington', 'Wilkes', 0.28),
  ('DEMO-005', '30680', 'Winder', 'Barrow', 0.47),
  ('DEMO-013', '30701', 'Calhoun', 'Gordon', 0.42),
  ('DEMO-013', '30705', 'Chatsworth', 'Murray', 0.27),
  ('DEMO-013', '30720', 'Dalton', null, 0.3),
  ('DEMO-013', '30736', 'Ringgold', 'Catoosa', 0.25),
  ('DEMO-013', '30753', '333265', null, 0.39),
  ('DEMO-007', '30809', '355729', null, 0.51),
  ('DEMO-007', '30813', 'Grovetown', 'Columbia', 0.5),
  ('DEMO-007', '30824', 'Thomson', 'McDuffie', 0.32),
  ('DEMO-007', '30830', 'Waynesboro', 'Burke', 0.39),
  ('DEMO-007', '30901', 'Augusta', 'Richmond', 3.0),
  ('DEMO-007', '30904', 'Augusta', 'Richmond', 0.78),
  ('DEMO-007', '30905', 'Augusta', 'Richmond', 0.58),
  ('DEMO-007', '30906', 'Augusta', 'Richmond', 0.71),
  ('DEMO-007', '30909', 'Augusta', 'Richmond', 0.67),
  ('DEMO-007', '30912', 'Augusta', 'Richmond', 0.84),
  ('DEMO-008', '31008', 'Byron', 'Peach', 0.53),
  ('DEMO-008', '31014', 'Cochran', 'Bleckley', 0.33),
  ('DEMO-010', '31015', 'Cordele', 'Crisp', 0.31),
  ('DEMO-008', '31021', 'Dublin', 'Laurens', 0.26),
  ('DEMO-008', '31023', 'Eastman', 'Dodge', 0.24),
  ('DEMO-002', '31024', 'Eatonton', 'Putnam', 0.31),
  ('DEMO-002', '31029', 'Forsyth', 'Monroe', 0.47),
  ('DEMO-008', '31036', 'Hawkinsville', 'Pulaski', 0.29),
  ('DEMO-008', '31061', 'Milledgeville', 'Baldwin', 0.35),
  ('DEMO-008', '31062', 'Milledgeville', 'Baldwin', 0.35),
  ('DEMO-008', '31063', 'Montezuma', 'Macon', 0.27),
  ('DEMO-002', '31064', 'Monticello', null, 0.5),
  ('DEMO-008', '31069', 'Perry', 'Houston', 0.37),
  ('DEMO-008', '31082', 'Sandersville', 'Washington', 0.26),
  ('DEMO-008', '31093', 'Warner Robins', 'Houston', 0.58),
  ('DEMO-008', '31201', 'Macon', 'Bibb', 3.0),
  ('DEMO-008', '31210', 'Macon', 'Bibb', 0.61),
  ('DEMO-008', '31217', 'Macon', 'Bibb', 0.68),
  ('DEMO-011', '31313', 'Hinesville', 'Liberty', 0.31),
  ('DEMO-011', '31314', '2402504', null, 0.32),
  ('DEMO-011', '31329', 'Springfield', null, 0.35),
  ('DEMO-011', '31401', 'Savannah', 'Chatham', 3.0),
  ('DEMO-011', '31404', 'Savannah', 'Chatham', 0.86),
  ('DEMO-011', '31405', 'Savannah', 'Chatham', 0.74),
  ('DEMO-011', '31406', 'Savannah', 'Chatham', 0.72),
  ('DEMO-011', '31419', 'Savannah', 'Chatham', 0.6),
  ('DEMO-012', '31501', 'Waycross', 'Ware', 0.19),
  ('DEMO-011', '31520', 'Brunswick', 'Glynn', 0.19),
  ('DEMO-011', '31522', 'Saint Simons Island', 'Glynn', 0.21),
  ('DEMO-012', '31533', 'Douglas', 'Coffee', 0.2),
  ('DEMO-011', '31545', 'Jesup', 'Wayne', 0.2),
  ('DEMO-012', '31601', 'Valdosta', 'Lowndes', 3.0),
  ('DEMO-012', '31602', 'Valdosta', 'Lowndes', 0.71),
  ('DEMO-012', '31620', 'Adel', 'Cook', 0.39),
  ('DEMO-012', '31634', 'Homerville', 'Clinch', 0.28),
  ('DEMO-012', '31635', 'Lakeland', 'Lanier', 0.36),
  ('DEMO-012', '31639', 'Nashville', 'Berrien', 0.33),
  ('DEMO-012', '31643', 'Quitman', 'Brooks', 0.54),
  ('DEMO-010', '31701', 'Albany', 'Dougherty', 3.0),
  ('DEMO-010', '31719', 'Americus', 'Sumter', 0.3),
  ('DEMO-010', '31730', 'Camilla', 'Mitchell', 0.37),
  ('DEMO-010', '31750', 'Fitzgerald', 'Ben Hill', 0.22),
  ('DEMO-010', '31768', 'Moultrie', 'Colquitt', 0.32),
  ('DEMO-010', '31774', 'Ocilla', 'Irwin', 0.23),
  ('DEMO-012', '31788', 'Moultrie', 'Colquitt', 0.33),
  ('DEMO-010', '31791', 'Sylvester', 'Worth', 0.5),
  ('DEMO-012', '31792', 'Thomasville', null, 0.27),
  ('DEMO-010', '31794', 'Tifton', 'Tift', 0.27),
  ('DEMO-009', '31830', 'Warm Springs', 'Meriwether', 0.32),
  ('DEMO-009', '31901', 'Columbus', 'Muscogee', 3.0),
  ('DEMO-009', '31904', 'Columbus', 'Muscogee', 0.71),
  ('DEMO-009', '31905', '2402494', null, 0.6),
  ('DEMO-009', '31907', 'Columbus', 'Muscogee', 0.76),
  ('DEMO-009', '31909', 'Columbus', 'Muscogee', 0.7),
  ('DEMO-010', '39819', 'Bainbridge', 'Decatur', 0.2),
  ('DEMO-010', '39823', 'Blakely', 'Early', 0.24),
  ('DEMO-012', '39828', 'Cairo', 'Grady', 0.23),
  ('DEMO-010', '39837', 'Colquitt', 'Miller', 0.27),
  ('DEMO-010', '39840', 'Cuthbert', 'Randolph', 0.29),
  ('DEMO-010', '39845', 'Donalsonville', 'Seminole', 0.2),
  ('DEMO-001', '30253', 'McDonough', 'Henry', 2),
  ('DEMO-001', '30252', 'McDonough', 'Henry', 1),
  ('DEMO-001', '30281', 'Stockbridge', 'Henry', 2),
  ('DEMO-001', '30228', 'Hampton', 'Henry', 1),
  ('DEMO-001', '30248', 'Locust Grove', 'Henry', 1),
  ('DEMO-001', '30294', 'Ellenwood', 'Henry', 1),
  ('DEMO-001', '30273', 'Rex', 'Clayton', 0.5),
  ('DEMO-001', '30236', 'Jonesboro', 'Clayton', 0.5),
  ('DEMO-001', '30094', 'Conyers', 'Rockdale', 0.5),
  ('DEMO-002', '30233', 'Jackson', 'Butts', 2),
  ('DEMO-002', '30234', 'Jenkinsburg', 'Butts', 1),
  ('DEMO-002', '30216', 'Flovilla', 'Butts', 1),
  ('DEMO-002', '30248', 'Locust Grove', 'Henry', 0.5),
  ('DEMO-002', '30252', 'McDonough', 'Henry', 0.5),
  ('DEMO-002', '30223', 'Griffin', 'Spalding', 1);

-- The agencies. rate = patients given blood per month once the program is running; scene = 911 scene responses per month (program form);
-- l1 / loc / loc2 / peds = where a shocked trauma patient, a medical patient, other trauma and a child are taken; peer = the neighbor agency whose
-- unit sometimes arrives first; air = the air medical agency that flies its sickest patients; ptype = blood product mix; s_* = supplier (ISBT FIN).
create temporary table demo_cfg (code text, nm text, short text, svc text, ostat text, otype text, city text, zip text, rate numeric, start_date date, ps date,
  phbt boolean, scene int, area int, pop int, trauma numeric, pen numeric, l1 text, loc text, loc2 text, peds text, peer text, air text, ptype text,
  s_wb text, s_rbc text, s_pl text, sup boolean) on commit drop;
insert into demo_cfg values
 ('DEMO-001','DEMO Alpha County EMS',       'Alpha',   '911 Response%','Non-Volunteer','Government%','McDonough',   '30253', 7, date '2024-10-01', date '2024-06-01', true, 1300, 327, 248000, .72, .45, 'Zulu',    'Xray',    'Xray',    'Whiskey', 'DEMO-002', 'DEMO-003', 'mix',  'D0001','D0002','D0001', true),
 ('DEMO-002','DEMO Bravo Fire Rescue',      'Bravo',   '911 Response%','Mixed',        'Fire%',      'Jackson',     '30233', 5, date '2025-03-01', date '2025-03-01', true, 1000, 190,  96000, .66, .35, 'Zulu',    'Yankee',  'Xray',    'Whiskey', 'DEMO-001', 'DEMO-003', 'mix',  'D0001','D0002','D0001', false),
 ('DEMO-003','DEMO Charlie Air Medical',    'Charlie', '%Air%',        'Non-Volunteer','Private%',   'Griffin',     '30223', 0, date '2024-10-01', null,              false,  90, 4200,2100000, .80, .40, 'Zulu',    'Zulu',    'Zulu',    'Whiskey', null,       null,       'wb',   'D0001','D0002','D0001', false),
 ('DEMO-004','DEMO Delta Metro EMS',        'Delta',   '911 Response%','Non-Volunteer','Government%','Atlanta',     '30318',14, date '2024-10-01', date '2024-03-01', true, 3800, 135, 520000, .78, .62, 'Zulu',    'Hawk',    'Hawk',    'Whiskey', 'DEMO-005', null,       'pair', 'D0001','D0006','D0006', true),
 ('DEMO-005','DEMO Echo Fire Rescue',       'Echo',    '911 Response%','Mixed',        'Fire%',      'Lawrenceville','30046',10, date '2025-01-01', date '2025-01-01', true, 2600, 430, 410000, .70, .52, 'Zulu',    'Garnet','Garnet','Whiskey', 'DEMO-004', null,       'mix',  'D0001','D0006','D0001', true),
 ('DEMO-006','DEMO Foxtrot County EMS',     'Foxtrot', '911 Response%','Non-Volunteer','Government%','Athens',       '30601', 5, date '2024-10-01', date '2024-08-15', true,  900, 300, 130000, .70, .30, 'Quebec',  'Quebec',  'Quebec',  'Whiskey', null,       'DEMO-014', 'wb',   'D0005','D0005','D0005', false),
 ('DEMO-007','DEMO Golf Regional EMS',      'Golf',    '911 Response%','Non-Volunteer','Government%','Augusta',      '30901', 7, date '2024-10-01', date '2024-05-01', true, 1700, 330, 205000, .76, .50, 'Victor',  'Victor',  'Victor',  'Victor',  null,       'DEMO-014', 'mix',  'D0008','D0008','D0008', false),
 ('DEMO-008','DEMO Hotel County EMS',       'Hotel',   '911 Response%','Non-Volunteer','Government%','Macon',        '31201', 6, date '2025-02-01', date '2025-02-01', true, 1500, 255, 155000, .72, .44, 'Uniform', 'Uniform', 'Uniform', 'Uniform', null,       'DEMO-003', 'wb',   'D0004','D0004','D0004', false),
 ('DEMO-009','DEMO India Rescue',           'India',   '911 Response%','Mixed',        'Fire%',      'Columbus',    '31901', 5, date '2025-06-01', date '2025-06-01', true, 1200, 220, 205000, .74, .48, 'Sierra',  'Sierra',  'Sierra',  'Sierra',  null,       'DEMO-003', 'mix',  'D0004','D0004','D0004', false),
 ('DEMO-010','DEMO Juliet Regional EMS',    'Juliet',  '911 Response%','Non-Volunteer','Government%','Albany',       '31701', 3, date '2025-10-01', date '2025-10-01', true,  800, 540,  86000, .68, .40, 'Romeo',   'Romeo',   'Romeo',   'Romeo',   null,       'DEMO-003', 'wb',   'D0007','D0007','D0007', false),
 ('DEMO-011','DEMO Kilo Coastal EMS',       'Kilo',    '911 Response%','Non-Volunteer','Government%','Savannah',     '31401', 6, date '2025-04-01', date '2025-04-01', true, 1900, 440, 295000, .74, .50, 'Tango',   'Tango',   'Tango',   'Tango',   null,       null,       'mix',  'D0003','D0003','D0003', false),
 ('DEMO-012','DEMO Lima County EMS',        'Lima',    '911 Response%','Mixed',        'Government%','Valdosta',     '31601', 3, date '2026-01-01', date '2026-01-15', true,  700, 500, 118000, .66, .36, 'Oscar',   'Oscar',   'Oscar',   'Oscar',   null,       'DEMO-003', 'wb',   'D0007','D0007','D0007', false),
 ('DEMO-013','DEMO Mike Mountain EMS',      'Mike',    '911 Response%','Non-Volunteer','Government%','Rome',          '30161', 4, date '2025-09-01', date '2025-09-01', true,  800, 520, 100000, .70, .32, 'Papa',    'Papa',    'Papa',    'Whiskey', null,       'DEMO-014', 'pair', 'D0005','D0005','D0005', false),
 ('DEMO-014','DEMO November Air Medical',   'November','%Air%',        'Non-Volunteer','Private%',   'Gainesville', '30501', 6, date '2024-10-01', date '2024-09-01', true,  110, 5200,2400000, .82, .45, 'Zulu',    'Quebec',  'Quebec',  'Whiskey', null,       null,       'mix',  'D0005','D0006','D0005', false);

-- Agencies. All are Georgia agencies on Eastern time. Charlie flies patients of the ground agencies and has no blood program of its own.
insert into transfuser.agency (state, state_agency_id, agency_number, name, primary_service_type, levels_of_service, organization_status, organizational_type,
  service_area_states, time_zone, daylight_savings, address_city, address_zip, contact_name, contact_email, contact_phone,
  medical_director_name, medical_director_email, medical_director_phone, is_phbt_program, phbt_start_date, is_demo)
  select '13', c.code, 'D' || right(c.code, 3), c.nm, pg_temp.pick('dAgency.09', c.svc), array[pg_temp.pick('dAgency.11', '%Paramedic%')],
         pg_temp.pick('dAgency.12', c.ostat), pg_temp.pick('dAgency.13', c.otype), array['13'], '1027005', '9923003', c.city, c.zip,
         'DEMO Contact ' || c.short, lower(c.short) || '@example.invalid', '000-000-01' || right(c.code, 2),
         'DEMO Director ' || c.short, 'director.' || lower(c.short) || '@example.invalid', '000-000-011' || right(c.code, 1), c.phbt, c.ps, true
  from demo_cfg c order by c.code;

-- Hospitals: Level 1 trauma centers in Atlanta, Augusta and Savannah, a pediatric trauma center in Atlanta, Level 2 and 3 centers in the regional cities
-- and community hospitals. 9908021 / -023 / -025 are Trauma Center Level 1 / 2 / 3, -011 Pediatric Center, -003 Burn Center, -007 Hospital (General).
insert into transfuser.facility (name, state, facility_type, designations, time_zone, daylight_savings, address_city, address_zip, contact_name, contact_email, is_demo)
  select h.nm, '13', '1701005', h.des, '1027005', '9923003', h.city, h.zip, 'DEMO Registrar ' || split_part(h.nm, ' ', 2), lower(split_part(h.nm, ' ', 2)) || '@example.invalid', true
  from (values
    ('DEMO Xray Regional Medical Center',       'Stockbridge',  '30281', array['9908025', '9908007']),
    ('DEMO Yankee Community Hospital',          'Jackson',      '30233', array['9908007']),
    ('DEMO Zulu Trauma Center',                 'Atlanta',      '30303', array['9908021', '9908003']),
    ('DEMO Whiskey Children''s Hospital',       'Atlanta',      '30329', array['9908021', '9908011']),
    ('DEMO Victor University Trauma Center',    'Augusta',      '30912', array['9908021', '9908003']),
    ('DEMO Uniform Medical Center',             'Macon',        '31201', array['9908023']),
    ('DEMO Tango Memorial Trauma Center',       'Savannah',     '31404', array['9908021']),
    ('DEMO Sierra Regional Medical Center',     'Columbus',     '31904', array['9908023']),
    ('DEMO Romeo Health Center',                'Albany',       '31701', array['9908025']),
    ('DEMO Quebec Regional Medical Center',     'Athens',       '30606', array['9908023']),
    ('DEMO Papa Valley Medical Center',         'Rome',         '30161', array['9908023']),
    ('DEMO Oscar Memorial Hospital',            'Valdosta',     '31602', array['9908025']),
    ('DEMO Hawk North Medical Center',          'Marietta',     '30060', array['9908023']),
    ('DEMO Garnet Regional Medical Center',   'Lawrenceville','30046', array['9908023'])) as h(nm, city, zip, des);
insert into transfuser.facility_location_code (facility_id, state, code)
  select id, state, 'DEMO-' || upper(substr(split_part(name, ' ', 2), 1, 1)) || '01' from transfuser.facility where is_demo;
-- a second campus of the same hospital
insert into transfuser.facility_location_code (facility_id, state, code)
  select id, state, 'DEMO-X02' from transfuser.facility where name = 'DEMO Xray Regional Medical Center';
create temporary table demo_hosp on commit drop as select id, split_part(name, ' ', 2) as short, name from transfuser.facility where is_demo;

-- Blood suppliers. The DEMO FINs are not real ISBT 128 facility numbers. D0002 and D0006 are hospital blood banks, the rest community blood centers.
insert into transfuser.blood_supplier (name, supplier_type, isbt_fin, fda_fei_number, aabb_accredited, facility_id, address_city, state, contact_name, contact_email, status, is_demo)
  select s.nm, case when s.hosp is null then 'community_blood_center' else 'hospital_blood_bank' end, s.fin, s.fei, 'yes', h.id, s.city, '13',
         'DEMO ' || s.contact, lower(replace(s.contact, ' ', '.')) || '@example.invalid', 'approved', true
  from (values
    ('DEMO Regional Blood Center',          'D0001', '0000000001', 'McDonough',   null,    'Donor Services'),
    ('DEMO Xray Hospital Blood Bank',       'D0002', '0000000002', 'Stockbridge', 'Xray',  'Blood Bank Supervisor'),
    ('DEMO Coastal Georgia Blood Center',   'D0003', '0000000003', 'Savannah',    null,    'Coastal Donor Services'),
    ('DEMO Central Georgia Blood Center',   'D0004', '0000000004', 'Macon',       null,    'Central Donor Services'),
    ('DEMO North Georgia Blood Center',     'D0005', '0000000005', 'Gainesville', null,    'North Donor Services'),
    ('DEMO Zulu Hospital Blood Bank',       'D0006', '0000000006', 'Atlanta',     'Zulu',  'Zulu Blood Bank Supervisor'),
    ('DEMO Southwest Georgia Blood Center', 'D0007', '0000000007', 'Albany',      null,    'Southwest Donor Services'),
    ('DEMO Augusta Area Blood Center',      'D0008', '0000000008', 'Augusta',     null,    'Augusta Donor Services')) as s(nm, fin, fei, city, hosp, contact)
  left join demo_hosp h on h.short = s.hosp;
insert into transfuser.blood_supplier (name, supplier_type, address_city, state, status, requested_by_agency_id, request_note, is_demo)
  select 'DEMO Regional Blood Ctr (Jackson branch)', 'community_blood_center', 'Jackson', '13', 'requested', a.id, 'DEMO request: may be the same as DEMO Regional Blood Center.', true
  from transfuser.agency a where a.state_agency_id = 'DEMO-002';

-- Users: one for each role, one with mixed grants, one with none. They sign in with the Keycloak users made by load.sh.
-- "demo-" usernames belong to the demo data. One that signed in after an earlier purge came back as an empty
-- account that is not flagged as demo: remove it, so the demo user can be made again.
update transfuser.app_user set oidc_subject = null where username like 'demo-%' and not is_demo;
delete from transfuser.app_user where username like 'demo-%' and not is_demo;
insert into transfuser.app_user (username, first_name, last_name, display_name, email, phone, is_demo)
  select u, 'DEMO', n, 'DEMO ' || n, u || '@example.invalid', '000-000-02' || lpad((row_number() over ())::text, 2, '0'), true
  from (values ('demo-admin', 'Admin'), ('demo-all-entry', 'All Data Entry'), ('demo-all-ems-entry', 'All EMS Data Entry'),
    ('demo-all-hosp-entry', 'All Hospital Data Entry'), ('demo-all-read', 'All Read Only'), ('demo-all-ems-read', 'All EMS Read Only'),
    ('demo-all-hosp-read', 'All Hospital Read Only'), ('demo-ems-entry', 'EMS Data Entry Alpha'), ('demo-hosp-entry', 'Hospital Data Entry Xray'),
    ('demo-ems-read', 'EMS Read Only Alpha'), ('demo-hosp-read', 'Hospital Read Only Xray'), ('demo-agency-admin', 'Agency Admin Alpha'),
    ('demo-hosp-admin', 'Hospital Admin Xray'), ('demo-mixed', 'Mixed Grants'), ('demo-nogrant', 'No Grants')) as t(u, n);

insert into transfuser.user_grant (user_id, role, agency_id, facility_id)
  select u.id, g.role, a.id, f.id
  from (values
    ('demo-admin', 'admin', null, null), ('demo-all-entry', 'all_data_entry', null, null), ('demo-all-ems-entry', 'all_ems_data_entry', null, null),
    ('demo-all-hosp-entry', 'all_hospital_data_entry', null, null), ('demo-all-read', 'all_read_only', null, null),
    ('demo-all-ems-read', 'all_ems_read_only', null, null), ('demo-all-hosp-read', 'all_hospital_read_only', null, null),
    ('demo-ems-entry', 'ems_data_entry', 'DEMO-001', null), ('demo-hosp-entry', 'hospital_data_entry', null, 'DEMO Xray Regional Medical Center'),
    ('demo-ems-read', 'ems_read_only', 'DEMO-001', null), ('demo-hosp-read', 'hospital_read_only', null, 'DEMO Xray Regional Medical Center'),
    ('demo-agency-admin', 'agency_admin', 'DEMO-001', null), ('demo-hosp-admin', 'hospital_admin', null, 'DEMO Xray Regional Medical Center'),
    ('demo-mixed', 'ems_read_only', 'DEMO-001', null), ('demo-mixed', 'ems_data_entry', 'DEMO-002', null),
    ('demo-mixed', 'hospital_data_entry', null, 'DEMO Xray Regional Medical Center'), ('demo-mixed', 'hospital_read_only', null, 'DEMO Yankee Community Hospital')
  ) as g(username, role, agency, facility)
  join transfuser.app_user u on u.username = g.username
  left join transfuser.agency a on a.state_agency_id = g.agency
  left join transfuser.facility f on f.name = g.facility;



-- EMS responses with vital signs, procedures, medications, transfusions, arrests and hospital follow-up.
-- Each agency's patients run from the month its program started (or October 2024) to October 2026: a program ramps up for its first
-- months, volume grows a little over the two years, summer is the busiest season, evenings and weekends the busiest hours, and blood
-- reaches the patient sooner as programs mature. The calls start between 1 October 2024 00:30 and 31 October 2026 20:00 local time, so every time of
-- every response is inside the period.
do $$
declare
  c record;
  v_agency uuid;
  mth date;
  i int;
  n_m int;
  mi int;
  ms int;
  v_n int := 0;
  v_unit int := 0;
  v_season numeric[] := array[0.85, 0.85, 0.95, 1.0, 1.05, 1.2, 1.25, 1.2, 1.05, 1.0, 0.95, 1.1];
  v_end timestamptz := timestamptz '2026-10-31 20:00:00-04';
  v_beg timestamptz := timestamptz '2024-10-01 00:30:00-04';
  v_data_end date := date '2026-10-31';
  v_c_svc text := pg_temp.pick('eResponse.05', '%911%');
  v_c_iv text := pg_temp.pick('list.Procedure', '%venous%');
  v_c_tq text := pg_temp.pick('list.Procedure', '%tourniquet%');
  v_c_txa text := pg_temp.pick('list.Medication', '%tranexamic%');
  v_c_ca text := pg_temp.pick('list.Medication', '%calcium%');
  v_r_iv text := pg_temp.pick('eMedications.04', 'Intravenous%');
  v_r_io text := pg_temp.pick('eMedications.04', 'Intraosseous%');
  v_u_g text := pg_temp.pick('eMedications.06', 'Grams%');
  v_u_ml text := pg_temp.pick('eMedications.06', 'Milliliters%');
  v_yes text := pg_temp.pick('eProcedures.06', 'Yes');
  v_response uuid; v_encounter uuid; v_facility uuid; v_case uuid;
  v_day date; v_dim int;
  v_notified timestamptz; v_scene timestamptz; v_left timestamptz; v_dest timestamptz; v_tx timestamptz;
  v_trauma boolean; v_child boolean; v_tier text; v_arrest boolean; v_dead boolean; v_pen boolean;
  v_age int; v_weight int; v_hr int; v_sbp int; v_units int; v_off int; v_progress numeric;
  v_bleed text; v_cause text; v_imp text; v_sym text; v_loc text; v_hosp text; v_place record;
  u int; v_pcat text; v_code text; v_sub text; v_fin text; v_vol int; v_abo text; v_rh text;
  v_dtype text; v_death timestamptz; v_arr timestamptz; v_fu numeric; v_cs timestamptz;
begin
  for c in select * from demo_cfg where rate > 0 order by code loop
    select id into v_agency from transfuser.agency where state = '13' and state_agency_id = c.code;
    for mth in select d::date from generate_series(greatest(date_trunc('month', c.start_date)::date, date '2024-10-01')::timestamp, timestamp '2026-10-01', interval '1 month') d loop
      mi := (extract(year from mth)::int - 2024) * 12 + extract(month from mth)::int - 10;
      ms := (extract(year from mth)::int - extract(year from c.start_date)::int) * 12 + extract(month from mth)::int - extract(month from c.start_date)::int;
      v_progress := mi / 24.0;
      v_dim := extract(day from (mth + interval '1 month' - interval '1 day'))::int;
      n_m := round(c.rate * least(1, 0.5 + 0.17 * ms) * (0.9 + 0.3 * v_progress) * v_season[extract(month from mth)::int] * (0.75 + random() * 0.5))::int;
      for i in 1 .. n_m loop
        v_n := v_n + 1;
        -- when: a day of the month (weekends and Fridays are busier), an hour (evenings are busier)
        v_day := mth + floor(random() * v_dim)::int;
        if extract(dow from v_day) between 1 and 4 and pg_temp.chance(0.3) then v_day := v_day + (5 - extract(dow from v_day)::int); end if;
        if v_day >= mth + v_dim then v_day := v_day - 7; end if;
        v_notified := date_trunc('minute', ((v_day::timestamp + make_interval(hours => pg_temp.hod(), mins => pg_temp.between(0, 59))) at time zone 'America/New_York'));
        v_notified := least(greatest(v_notified, v_beg), v_end);

        -- who: mostly injured adults; a few children and medical bleeds. The tier is how sick the patient is before blood.
        v_trauma := pg_temp.chance(c.trauma);
        v_child := pg_temp.chance(0.09);
        v_tier := case when pg_temp.chance(case when v_trauma then 0.36 else 0.28 end) then 'A' when pg_temp.chance(0.45) then 'B' else 'C' end;
        v_arrest := pg_temp.chance(case v_tier when 'A' then 0.17 when 'B' then 0.05 else 0.02 end);
        v_pen := v_trauma and pg_temp.chance(c.pen);
        v_age := case when v_child then pg_temp.between(1, 15) when v_trauma then (case when pg_temp.chance(0.75) then pg_temp.between(18, 48) else pg_temp.between(49, 88) end)
                      else pg_temp.between(40, 92) end;
        v_weight := case when v_child then 10 + v_age * 3 + pg_temp.between(0, 6) else pg_temp.between(52, 125) end;
        v_bleed := case
          when v_pen then pg_temp.wpick(array['shooting', 'stabbing', 'blast'], array[65, 28, 7])
          when v_trauma then pg_temp.wpick(array['mvc', 'fall', 'assault', 'pedestrian_struck'], array[55, 20, 10, 15])
          when v_child then pg_temp.wpick(array['gi_bleed', 'vascular_access_device', 'other_medical'], array[40, 15, 45])
          else pg_temp.wpick(array['gi_bleed', 'vaginal_bleed', 'peripartum', 'vascular_access_device', 'chronic_wound', 'other_medical'], array[44, 12, 10, 8, 5, 21]) end;
        v_cause := case v_bleed
          when 'shooting' then pg_temp.wpick(array['X95.9', 'Y08'], array[85, 15])
          when 'stabbing' then 'X99.9'
          when 'blast' then 'W20'
          when 'mvc' then pg_temp.wpick(array['V49.6', 'Y32', 'V29.9', 'V29.3'], array[45, 25, 15, 15])
          when 'fall' then pg_temp.wpick(array['W19', 'Y30', 'W18'], array[50, 30, 20])
          when 'assault' then pg_temp.wpick(array['Y00', 'Y04'], array[60, 40])
          when 'pedestrian_struck' then 'V40.9'
          else null end;
        v_imp := case
          when v_trauma then pg_temp.wpick(array['T07', 'R58', 'S39.93', 'S29.9', 'S09.90', 'S79.92', 'T14.90', 'T79.9'], array[30, 12, 10, 10, 6, 7, 15, 10])
          when v_bleed = 'gi_bleed' then pg_temp.wpick(array['K92.2', 'R58', 'I95.9'], array[78, 12, 10])
          when v_bleed = 'vaginal_bleed' then 'N93.9'
          when v_bleed = 'peripartum' then 'O26.90'
          else pg_temp.wpick(array['R58', 'I95.9', 'R55'], array[50, 30, 20]) end;
        v_sym := case when v_trauma then pg_temp.wpick(array['T07', 'R58', 'S09.90', 'G89.11', 'R40.20'], array[30, 25, 10, 20, 15])
                      else pg_temp.wpick(array['R58', 'R53.1', 'R40.20', 'R10.9'], array[40, 25, 20, 15]) end;
        v_loc := case when v_trauma then pg_temp.wpick(array['Y92.4', 'Y92.0', 'Y92.03', 'Y92.481', 'Y92.51', 'Y92.480', 'Y92.6', 'Y92.8'], array[36, 18, 12, 8, 7, 6, 5, 8])
                      else pg_temp.wpick(array['Y92.0', 'Y92.03', 'Y92.12', 'Y92.531', 'Y92.8'], array[55, 18, 12, 5, 10]) end;
        v_hosp := case when v_child then c.peds
                       when v_trauma and (v_tier = 'A' or pg_temp.chance(0.25)) then c.l1
                       when v_trauma then c.loc2
                       else c.loc end;
        select id into v_facility from demo_hosp where short = v_hosp;
        select zip, city, county into v_place from demo_place where agency = c.code order by power(random(), 1.0 / w) desc limit 1;

        -- times: blood reaches the patient sooner as the program matures
        v_scene := v_notified + pg_temp.between(5, 16) * interval '1 minute';
        v_off := greatest(4, round(17 - 8 * v_progress)::int + pg_temp.between(-5, 6));
        v_tx := v_scene + v_off * interval '1 minute';
        v_left := v_tx + pg_temp.between(5, 15) * interval '1 minute';
        v_dest := v_left + pg_temp.between(8, 30) * interval '1 minute';
        v_units := case when pg_temp.chance(0.45) then 1 when pg_temp.chance(0.58) then 2 when pg_temp.chance(0.65) then 3 else 4 end;

        insert into transfuser.ems_response (agency_id, unit_call_sign, service_requested, destination_facility_id, transport_disposition, psap_call_at, unit_notified_at,
            unit_enroute_at, arrived_scene_at, arrived_patient_at, left_scene_at, arrived_destination_at, transfer_of_care_at, back_in_service_at,
            incident_location_type, incident_city, incident_county, incident_state, incident_zip, age, age_units, sex, race, weight_kg, primary_symptom, primary_impression, cause_of_injury,
            bleeding_cause, alcohol_drug_indicators, anticoagulant_use, antiplatelet_use, airway_self_protected, notes)
        values (v_agency, 'DEMO-M' || pg_temp.between(1, 9), v_c_svc, v_facility, '4230001',
            v_notified - interval '2 minutes', v_notified, v_notified + interval '1 minute', v_scene, v_scene + interval '2 minutes',
            v_left, v_dest, v_dest + interval '6 minutes', v_dest + interval '35 minutes',
            v_loc, v_place.city, v_place.county, '13', v_place.zip, v_age, '2516009',
            pg_temp.wpick(array['9919003', '9919001'], array[case when v_trauma then 78 else 52 end, case when v_trauma then 22 else 48 end]),
            array[pg_temp.wpick(array['2514011', '2514005', '2514007', '2514003', '2514001', '2514013'], array[42, 38, 12, 3, 2, 3])], v_weight, v_sym, v_imp, v_cause,
            v_bleed, case when pg_temp.chance(0.2) then array[pg_temp.pick('eHistory.17')] end,
            (array['yes', 'no', 'no', 'unknown'])[pg_temp.between(1, 4)], (array['yes', 'no', 'no', 'unknown'])[pg_temp.between(1, 4)],
            (array['yes', 'yes', 'no'])[pg_temp.between(1, 3)], 'DEMO record ' || v_n)
        returning id into v_response;
        select case_id into v_case from transfuser.ems_response where id = v_response;

        insert into transfuser_phi.response_identifier (response_id, pcr_number, incident_number, response_number)
        values (v_response, 'DEMO-PCR-' || lpad(v_n::text, 5, '0'), 'DEMO-INC-' || lpad(v_n::text, 5, '0'), 'DEMO-RSP-' || lpad(v_n::text, 5, '0'));

        -- vital signs: initial, just before blood, first after blood, hand-off
        v_hr := case v_tier when 'A' then pg_temp.between(114, 152) when 'B' then pg_temp.between(98, 132) else pg_temp.between(72, 104) end;
        v_sbp := case v_tier when 'A' then pg_temp.between(44, 89) when 'B' then pg_temp.between(88, 112) else pg_temp.between(100, 142) end;
        insert into transfuser.vital_sign (response_id, taken_at, prior_to_ems_care, cardiac_rhythm, sbp, dbp, bp_method, heart_rate, spo2, resp_rate, etco2, gcs_total, avpu)
        select v_response, t.at, pg_temp.pick('eVitals.02', 'No'), pg_temp.pick('eVitals.03', 'Sinus Tachycardia'), t.sbp, round(t.sbp * 0.62), pg_temp.pick('eVitals.08', '%Automated%'),
               t.hr, pg_temp.between(case v_tier when 'A' then 84 else 90 end, 99), pg_temp.between(14, 30), pg_temp.between(22, 40), pg_temp.between(9, 15), pg_temp.pick('eVitals.26')
        from (values (v_scene + interval '4 minutes', v_hr, v_sbp),
                     (v_tx - interval '2 minutes', v_hr + pg_temp.between(0, 8), v_sbp - pg_temp.between(0, 8)),
                     (v_tx + interval '9 minutes', v_hr - pg_temp.between(4, 18), v_sbp + (case v_tier when 'A' then pg_temp.between(14, 38) else pg_temp.between(6, 22) end)),
                     (v_dest, v_hr - pg_temp.between(8, 26), v_sbp + (case v_tier when 'A' then pg_temp.between(18, 44) else pg_temp.between(10, 30) end))) as t(at, hr, sbp);
        update transfuser.vital_sign v set gcs_eye = g.e, gcs_verbal = g.v, gcs_motor = g.m, gcs_total = g.e + g.v + g.m
          from (select id, pg_temp.between(2, 4) as e, pg_temp.between(2, 5) as v, pg_temp.between(4, 6) as m from transfuser.vital_sign where response_id = v_response) g
          where g.id = v.id;
        update transfuser.ems_response set dispatch_notified_at = psap_call_at + interval '1 minute', dispatch_acknowledged_at = unit_notified_at + interval '20 seconds',
               call_completed_at = back_in_service_at + interval '10 minutes', back_at_home_at = back_in_service_at + interval '18 minutes'
          where id = v_response;

        insert into transfuser.procedure_performed (response_id, performed_at, procedure_code, attempts, successful)
        values (v_response, v_tx, '116859006', 1, v_yes);
        insert into transfuser.procedure_performed (response_id, performed_at, procedure_code, equipment_size, attempts, successful, vascular_access_location)
        values (v_response, v_scene + interval '3 minutes', v_c_iv, (array['16', '18', '20'])[pg_temp.between(1, 3)], pg_temp.between(1, 2), v_yes, pg_temp.pick('eProcedures.13', '%Antecubital%'));
        if v_trauma and pg_temp.chance(0.45) then
          insert into transfuser.procedure_performed (response_id, performed_at, procedure_code, attempts, successful)
          values (v_response, v_scene + interval '2 minutes', v_c_tq, 1, v_yes);
        end if;
        if pg_temp.chance(case when v_trauma then 0.75 else 0.45 end) then
          insert into transfuser.medication_administered (response_id, administered_at, medication_code, route, dose, dose_units)
          values (v_response, v_tx - interval '3 minutes', v_c_txa, v_r_iv, 1, v_u_g);
        end if;
        if pg_temp.chance(0.5) then
          insert into transfuser.medication_administered (response_id, administered_at, medication_code, route, dose, dose_units)
          values (v_response, v_tx + interval '4 minutes', v_c_ca, v_r_iv, 1, v_u_g);
        end if;

        -- blood products, one row per unit: this agency's mix, from its suppliers (the unit number starts with the supplier's FIN)
        for u in 1 .. v_units loop
          v_unit := v_unit + 1;
          v_pcat := case c.ptype
            when 'wb' then pg_temp.wpick(array['wb', 'wb_oneg'], array[92, 8])
            when 'mix' then pg_temp.wpick(array['wb', 'prbc', 'plasma', 'dried'], array[48, 22, 24, 6])
            else case when u % 2 = 1 then pg_temp.wpick(array['prbc', 'wb'], array[85, 15]) else pg_temp.wpick(array['plasma', 'dried'], array[90, 10]) end end;
          v_code := case v_pcat when 'prbc' then '71493000' when 'plasma' then '116861002' when 'dried' then '116861002' else '33389009' end;
          v_sub := case v_pcat when 'wb' then 'ltowb' when 'wb_oneg' then 'o_neg_whole_blood' when 'plasma' then 'liquid_plasma' when 'dried' then 'dried_plasma' end;
          v_fin := case v_pcat when 'prbc' then c.s_rbc when 'plasma' then c.s_pl when 'dried' then c.s_pl else c.s_wb end;
          v_vol := case v_pcat when 'prbc' then 300 when 'plasma' then 250 when 'dried' then 200 else 500 end;
          v_abo := case when v_pcat in ('plasma', 'dried') then (array['AB', 'A'])[pg_temp.between(1, 2)] else 'O' end;
          v_rh := case v_pcat when 'wb_oneg' then 'negative' when 'prbc' then (array['positive', 'positive', 'negative'])[pg_temp.between(1, 3)]
                              when 'wb' then (array['positive', 'positive', 'positive', 'negative'])[pg_temp.between(1, 4)] else 'positive' end;
          insert into transfuser.transfusion (response_id, started_at, stopped_at, product_code, product_subtype, route, volume, volume_units, unit_number, donor_abo, donor_rh)
          values (v_response, v_tx + (u - 1) * interval '11 minutes', v_tx + (u - 1) * interval '11 minutes' + pg_temp.between(6, 14) * interval '1 minute',
                  v_code, v_sub, case when pg_temp.chance(0.85) then v_r_iv else v_r_io end, v_vol, v_u_ml,
                  v_fin || to_char(v_tx, 'YY') || lpad(v_unit::text, 6, '0'), v_abo, v_rh);
        end loop;
        -- complications of a unit: most have none, a few have one or two (eMedications.08 takes more than one)
        update transfuser.transfusion set complication = case when pg_temp.chance(0.9) then array['3708031']
                 when pg_temp.chance(0.5) then array['3708043', '3708045'] else array['3708037'] end
          where response_id = v_response and pg_temp.chance(0.6);

        if v_arrest then
          insert into transfuser.cardiac_arrest (response_id, cardiac_arrest, etiology, witnessed_by, first_monitored_rhythm, pea_qrs, rosc, who_initiated_cpr, arrest_at, end_of_event)
          values (v_response, pg_temp.pick('eArrest.01', 'Yes%'), pg_temp.pick('eArrest.02'), array[pg_temp.pick('eArrest.04')], pg_temp.pick('eArrest.11'),
                  (array['wide', 'narrow', 'unknown'])[pg_temp.between(1, 3)], array[pg_temp.pick('eArrest.12')], pg_temp.pick('eArrest.20'),
                  v_scene + interval '10 minutes', pg_temp.pick('eArrest.18'));
        end if;

        -- Hospital follow-up for most patients; the newest are still waiting for theirs.
        v_fu := case when v_notified > timestamptz '2026-09-15 00:00:00-04' then 0.4 else 0.92 end;
        if pg_temp.chance(v_fu) then
          v_dead := pg_temp.chance(case when v_arrest then 0.78 else case v_tier when 'A' then 0.24 when 'B' then 0.09 else 0.04 end end);
          v_arr := v_dest + interval '3 minutes';
          -- when a patient who dies does: in the ED, within 6, 24 or 72 hours, or later in the 30 days
          v_dtype := case when v_dead then pg_temp.wpick(array['ed', 'h6', 'h24', 'h72', 'd30'], array[20, 35, 20, 10, 15]) end;
          v_death := case v_dtype when 'ed' then v_arr + pg_temp.between(5, 50) * interval '1 minute' when 'h6' then v_arr + pg_temp.between(60, 350) * interval '1 minute'
                       when 'h24' then v_arr + pg_temp.between(8, 23) * interval '1 hour' when 'h72' then v_arr + pg_temp.between(26, 71) * interval '1 hour'
                       when 'd30' then v_arr + pg_temp.between(4, 29) * interval '1 day' end;
          insert into transfuser.hospital_encounter (case_id, facility_id, ed_arrival_at, initial_weight_kg, iss, blood_type, rh_status, prbc_4h_ml, whole_blood_4h_ml,
              plasma_4h_ml, platelets_4h_ml, cryo_4h_ml, surgery_hemorrhage_control, angiography, ed_txa, ed_disposition, hospital_disposition,
              hospital_discharge_at, icu_los_days, alive_at_arrival, alive_6h, alive_12h, alive_24h, alive_72h, alive_30d, death_at, death_from_hemorrhage,
              transfusion_reaction_24h, notes)
          values (v_case, v_facility, v_arr, v_weight,
              case when v_trauma then (case v_tier when 'A' then pg_temp.between(16, 50) when 'B' then pg_temp.between(9, 34) else pg_temp.between(4, 25) end) end,
              (array['A', 'B', 'AB', 'O', 'O'])[pg_temp.between(1, 5)], (array['positive', 'positive', 'negative'])[pg_temp.between(1, 3)],
              pg_temp.between(0, 4) * 300, pg_temp.between(0, 3) * 500, pg_temp.between(0, 4) * 250, pg_temp.between(0, 1) * 300, 0,
              (array['1', '1', '2', '3', '5'])[pg_temp.between(1, 5)], (array['1', '1', '1', '2', '3'])[pg_temp.between(1, 5)], (array['yes', 'no', 'no'])[pg_temp.between(1, 3)],
              case when v_dtype = 'ed' then '5' else pg_temp.wpick(array['7', '8', '3', '1', '11', '2'], array[45, 30, 10, 8, 4, 3]) end,
              case when v_dead then '5' else pg_temp.wpick(array['6', '11', '7', '3', '1'], array[50, 18, 14, 12, 6]) end,
              case when not v_dead then v_dest + pg_temp.between(1, 21) * interval '1 day' end, case when v_dtype = 'ed' then 0 else pg_temp.between(0, 9) end,
              case when v_dtype = 'ed' then 'no' else 'yes' end,
              case when v_dtype in ('ed', 'h6') then 'no' else 'yes' end, case when v_dtype in ('ed', 'h6') then 'no' else 'yes' end,
              case when v_dtype in ('ed', 'h6', 'h24') then 'no' else 'yes' end, case when v_dtype in ('ed', 'h6', 'h24', 'h72') then 'no' else 'yes' end,
              case when v_dead then 'no' when v_dest + interval '30 days' > v_data_end::timestamptz then null else 'yes' end,
              v_death, case when v_dead then (array['yes', 'yes', 'no'])[pg_temp.between(1, 3)] end,
              case when pg_temp.chance(0.06) then 'yes' else 'no' end, 'DEMO follow-up ' || v_n)
          returning id into v_encounter;
          insert into transfuser_phi.encounter_identifier (encounter_id, mrn, csn)
          values (v_encounter, 'DEMO-MRN-' || lpad(v_n::text, 5, '0'), 'DEMO-CSN-' || lpad(v_n::text, 5, '0'));
          insert into transfuser.hospital_lab (encounter_id, lab_type, drawn_at, value, units) values
            (v_encounter, 'hemoglobin', v_arr + interval '9 minutes', round((case v_tier when 'A' then 5.8 + random() * 6 else 7.5 + random() * 7 end)::numeric, 1), 'g/dL'),
            (v_encounter, 'lactate', v_arr + interval '9 minutes', round((case v_tier when 'A' then 3 + random() * 9 else 1.2 + random() * 5 end)::numeric, 1), 'mmol/L'),
            (v_encounter, 'inr', v_arr + interval '9 minutes', round((0.9 + random() * 1.4)::numeric, 1), null);
          if pg_temp.chance(0.35) then
            insert into transfuser.hospital_procedure (encounter_id, category, performed_at)
            values (v_encounter, (array['exploratory_laparotomy', 'thoracostomy', 'intubation', 'angiography', 'thoracotomy_sternotomy'])[pg_temp.between(1, 5)], v_arr + interval '50 minutes');
          end if;
          insert into transfuser.transfusion_reaction (encounter_id, reaction_type, recognized_at, notes)
            select v_encounter, (array['allergic', 'febrile_non_hemolytic', 'taco'])[pg_temp.between(1, 3)], v_arr + interval '5 hours', 'DEMO reaction'
            from transfuser.hospital_encounter e where e.id = v_encounter and e.transfusion_reaction_24h = 'yes';
        end if;
      end loop;
    end loop;
  end loop;
  raise notice 'demo: % EMS responses with blood', v_n;
end $$;

-- Linked PCRs: the same patient seen by more than one unit. The transporting unit's PCR becomes the master record.
do $$
declare
  v_main transfuser.ems_response;
  v_cfg record;
  v_new uuid;
  v_peer uuid;
  v_air uuid;
  v_dest uuid;
  v_n int := 0;
  v_unit int := 900000;
  v_hosp text;
begin
  -- 1. A first-response unit of the neighboring agency reaches some patients first; in four of ten it starts the blood.
  for v_main in select r.* from transfuser.ems_response r join transfuser.agency a on a.id = r.agency_id join demo_cfg c on c.code = a.state_agency_id
                where r.is_demo and r.unit_call_sign like 'DEMO-M%' and c.peer is not null and random() < 0.04 order by r.unit_notified_at loop
    select c.* into v_cfg from demo_cfg c join transfuser.agency a on a.state_agency_id = c.code where a.id = v_main.agency_id;
    select id into v_peer from transfuser.agency where state = '13' and state_agency_id = v_cfg.peer;
    v_n := v_n + 1;
    insert into transfuser.ems_response (agency_id, unit_call_sign, service_requested, transport_disposition, unit_notified_at, unit_enroute_at,
        arrived_scene_at, arrived_patient_at, incident_location_type, incident_city, incident_county, incident_zip, incident_state, age, age_units, sex, bleeding_cause, notes)
    values (v_peer, 'DEMO-QRV' || (v_n % 9 + 1), v_main.service_requested, '4230005', v_main.unit_notified_at - interval '1 minute', v_main.unit_notified_at,
        v_main.arrived_scene_at - interval '6 minutes', v_main.arrived_scene_at - interval '5 minutes', v_main.incident_location_type,
        v_main.incident_city, v_main.incident_county, v_main.incident_zip, '13', v_main.age, v_main.age_units, v_main.sex, v_main.bleeding_cause,
        'DEMO first-response unit, linked to the transporting PCR')
    returning id into v_new;
    insert into transfuser_phi.response_identifier (response_id, pcr_number, incident_number)
    values (v_new, 'DEMO-PCR-L' || lpad(v_n::text, 4, '0'), 'DEMO-INC-L' || lpad(v_n::text, 4, '0'));
    insert into transfuser.vital_sign (response_id, taken_at, heart_rate, sbp, dbp, spo2, resp_rate)
    values (v_new, v_main.arrived_scene_at - interval '4 minutes', pg_temp.between(118, 146), pg_temp.between(64, 88), 50, pg_temp.between(88, 97), pg_temp.between(18, 30));
    if random() < 0.4 then
      v_unit := v_unit + 1;
      insert into transfuser.procedure_performed (response_id, performed_at, procedure_code) values (v_new, v_main.arrived_scene_at - interval '2 minutes', '116859006');
      insert into transfuser.transfusion (response_id, started_at, stopped_at, product_code, product_subtype, route, volume, volume_units, unit_number, donor_abo, donor_rh)
      select v_new, v_main.arrived_scene_at - interval '2 minutes', v_main.arrived_scene_at + interval '8 minutes', '33389009', 'ltowb',
             pg_temp.pick('eMedications.04', 'Intravenous%'), 500, pg_temp.pick('eMedications.06', 'Milliliters%'),
             p.s_wb || to_char(v_main.arrived_scene_at, 'YY') || lpad(v_unit::text, 6, '0'), 'O', 'positive'
      from demo_cfg p where p.code = v_cfg.peer;
    end if;
    update transfuser.ems_response set case_id = v_main.case_id where id = v_new;
  end loop;

  -- 2. Some patients get blood from the ground crew and are then flown by the air medical agency. The flight transports,
  --    so its PCR is the master record, and it takes the patient to a Level 1 or pediatric center.
  v_n := 0;
  for v_main in select r.* from transfuser.ems_response r join transfuser.agency a on a.id = r.agency_id join demo_cfg c on c.code = a.state_agency_id
                where r.is_demo and r.unit_call_sign like 'DEMO-M%' and c.air is not null and r.destination_facility_id is not null and random() < 0.07 order by r.unit_notified_at loop
    select c.* into v_cfg from demo_cfg c join transfuser.agency a on a.state_agency_id = c.code where a.id = v_main.agency_id;
    select id into v_air from transfuser.agency where state = '13' and state_agency_id = v_cfg.air;
    select h.id into v_dest from demo_hosp h where h.short = (case when v_main.age < 16 then v_cfg.peds else v_cfg.l1 end);
    v_n := v_n + 1;
    insert into transfuser.ems_response (agency_id, unit_call_sign, service_requested, destination_facility_id, transport_disposition, unit_notified_at,
        unit_enroute_at, arrived_scene_at, arrived_patient_at, left_scene_at, arrived_destination_at, transfer_of_care_at,
        incident_city, incident_county, incident_zip, incident_state, age, age_units, sex, weight_kg, primary_impression, cause_of_injury, bleeding_cause, notes)
    values (v_air, 'DEMO-AIR' || (v_n % 4 + 1), v_main.service_requested, v_dest, '4230001', v_main.arrived_scene_at + interval '4 minutes',
        v_main.arrived_scene_at + interval '8 minutes', v_main.left_scene_at + interval '2 minutes', v_main.left_scene_at + interval '3 minutes',
        v_main.left_scene_at + interval '12 minutes', v_main.arrived_destination_at + interval '4 minutes', v_main.transfer_of_care_at + interval '4 minutes',
        v_main.incident_city, v_main.incident_county, v_main.incident_zip, '13', v_main.age, v_main.age_units, v_main.sex, v_main.weight_kg, v_main.primary_impression, v_main.cause_of_injury, v_main.bleeding_cause,
        'DEMO flight, linked to the ground PCR that gave the blood')
    returning id into v_new;
    insert into transfuser_phi.response_identifier (response_id, pcr_number, incident_number)
    values (v_new, 'DEMO-PCR-A' || lpad(v_n::text, 4, '0'), 'DEMO-INC-A' || lpad(v_n::text, 4, '0'));
    insert into transfuser.vital_sign (response_id, taken_at, heart_rate, sbp, dbp, spo2, resp_rate)
    values (v_new, v_main.left_scene_at + interval '6 minutes', pg_temp.between(96, 120), pg_temp.between(92, 116), 60, pg_temp.between(93, 99), pg_temp.between(14, 24)),
           (v_new, v_main.arrived_destination_at - interval '1 minute', pg_temp.between(90, 112), pg_temp.between(98, 122), 64, pg_temp.between(94, 99), pg_temp.between(14, 22));
    -- the ground crew did not transport
    update transfuser.ems_response set transport_disposition = '4230005', destination_facility_id = null, arrived_destination_at = null,
           transfer_of_care_at = null, left_scene_at = v_main.left_scene_at + interval '12 minutes' where id = v_main.id;
    update transfuser.ems_response set case_id = v_main.case_id where id = v_new;
    -- the follow-up, if there is one, belongs to the hospital the flight went to
    update transfuser.hospital_encounter set facility_id = v_dest where case_id = v_main.case_id;
  end loop;

  -- 3. Two units of the same agency on one incident: the supervisor unit of the three busiest agencies also responds to some patients. Its PCR has the
  --    same incident number as the ambulance's, its own response number and its own PCR number. Most are linked to the patient; one in five is left for the
  --    linking menu to suggest.
  v_n := 0;
  for v_main in select r.* from transfuser.ems_response r join transfuser.agency a on a.id = r.agency_id
                where r.is_demo and r.unit_call_sign like 'DEMO-M%' and a.state_agency_id in ('DEMO-001', 'DEMO-004', 'DEMO-005') and random() < 0.03 order by r.unit_notified_at loop
    v_n := v_n + 1;
    insert into transfuser.ems_response (agency_id, unit_call_sign, service_requested, transport_disposition, unit_notified_at, unit_enroute_at,
        arrived_scene_at, arrived_patient_at, incident_location_type, incident_city, incident_county, incident_zip, incident_state, age, age_units, sex, bleeding_cause, notes)
    values (v_main.agency_id, 'DEMO-SUP1', v_main.service_requested, '4230005', v_main.unit_notified_at + interval '1 minute', v_main.unit_notified_at + interval '2 minutes',
        v_main.arrived_scene_at + interval '3 minutes', v_main.arrived_scene_at + interval '4 minutes', v_main.incident_location_type,
        v_main.incident_city, v_main.incident_county, v_main.incident_zip, '13', v_main.age, v_main.age_units, v_main.sex, v_main.bleeding_cause,
        'DEMO supervisor unit on the same incident as the ambulance' || case when v_n % 5 = 0 then ', not linked yet' else '' end)
    returning id into v_new;
    insert into transfuser_phi.response_identifier (response_id, pcr_number, incident_number, response_number)
    select v_new, 'DEMO-PCR-S' || lpad(v_n::text, 4, '0'), i.incident_number, 'DEMO-RSP-S' || lpad(v_n::text, 4, '0')
    from transfuser_phi.response_identifier i where i.response_id = v_main.id;
    insert into transfuser.vital_sign (response_id, taken_at, heart_rate, sbp, dbp, spo2, resp_rate)
    values (v_new, v_main.arrived_scene_at + interval '6 minutes', pg_temp.between(104, 138), pg_temp.between(70, 96), 54, pg_temp.between(90, 98), pg_temp.between(16, 28));
    if v_n % 5 <> 0 then
      update transfuser.ems_response set case_id = v_main.case_id where id = v_new;
    end if;
  end loop;
end $$;

-- Program forms. A monthly report for every month an agency's program ran in the period (an agency without a program: every month); annual statistics for 2025.
insert into transfuser.agency_monthly_report (agency_id, report_year, report_month, status, program_status, service_area_size, service_area_population,
    scene_responses, total_responses, transport_volume, patient_contact_volume, billable_calls, notes)
  select a.id, extract(year from m)::int, extract(month from m)::int,
         case when m::date = date '2026-10-01' and c.code = 'DEMO-001' then 'draft' else 'submitted' end,
         case when c.phbt then 'active' end, c.area, c.pop, v.scene, v.scene + v.extra, round(v.scene * 0.68), round(v.scene * 0.82), round(v.scene * 0.6),
         'DEMO monthly report'
  from demo_cfg c
  join transfuser.agency a on a.state = '13' and a.state_agency_id = c.code
  cross join lateral generate_series((case when c.phbt then greatest(date_trunc('month', c.start_date)::date, date '2024-10-01') else date '2024-10-01' end)::timestamp,
                                     timestamp '2026-10-01', interval '1 month') m
  cross join lateral (select round(c.scene * (0.9 + 0.2 * random()) * (0.96 + 0.08 * extract(month from m) / 12))::int as scene,
                             round(c.scene * (0.1 + 0.15 * random()))::int as extra) v;

-- Inventory by product and supplier, for each product and supplier an agency gave. Units transfused are not entered: they are counted from the PCRs.
-- Each month starts with what the month before left: on hand + received - transfused - returned - expired - wasted.
do $$
declare
  v_row record;
  v_rep record;
  v_on int; v_used int; v_ret int; v_exp int; v_was int; v_target int; v_recv int;
begin
  for v_row in select distinct r.agency_id, a.state_agency_id as code, transfuser.product_category(t.product_code, t.product_subtype) as category, t.supplier_id
               from transfuser.transfusion t join transfuser.ems_response r on r.id = t.response_id join transfuser.agency a on a.id = r.agency_id
               where a.is_demo and a.is_phbt_program and t.supplier_id is not null order by 2, 3, 4 loop
    v_on := pg_temp.between(2, 5);
    for v_rep in select r.id, r.report_year as y, r.report_month as m from transfuser.agency_monthly_report r
                 where r.agency_id = v_row.agency_id order by r.report_year, r.report_month loop
      select coalesce(sum((x ->> 'units')::int), 0) into v_used
        from jsonb_array_elements(transfuser.monthly_calculated(v_row.agency_id, v_rep.y, v_rep.m) -> 'by_product_supplier') x
        where x ->> 'product_category' = v_row.category and nullif(x ->> 'supplier_id', '')::uuid = v_row.supplier_id;
      v_ret := pg_temp.between(0, 3);
      v_exp := case when pg_temp.chance(0.2) then 1 else 0 end;
      v_was := case when pg_temp.chance(0.15) then 1 else 0 end;
      v_target := pg_temp.between(2, 5 + (select round(c.rate / 3)::int from demo_cfg c where c.code = v_row.code));
      v_recv := v_target - v_on + v_used + v_ret + v_exp + v_was;
      if v_recv < 0 then v_ret := v_ret - v_recv; v_recv := 0; end if;
      insert into transfuser.agency_monthly_inventory (monthly_id, product_category, supplier_id, units_on_hand, units_received, units_returned, units_expired, units_wasted)
      values (v_rep.id, v_row.category, v_row.supplier_id, v_on, v_recv, v_ret, v_exp, v_was);
      v_on := v_target;
    end loop;
  end loop;
  -- One count that does not agree with the carry-over, in Alpha's latest month (a draft), for the form to flag.
  update transfuser.agency_monthly_inventory i set units_on_hand = i.units_on_hand + 1
  from transfuser.agency_monthly_report r join transfuser.agency a on a.id = r.agency_id
  where i.monthly_id = r.id and a.state_agency_id = 'DEMO-001' and i.product_category = 'whole_blood'
    and r.report_year = 2026 and r.report_month = 10;
end $$;

insert into transfuser.agency_annual_statistic (agency_id, stat_year, status, service_area_size, service_area_population, scene_responses, total_responses,
    transport_volume, patient_contact_volume, billable_calls, notes)
  select a.id, 2025, 'submitted', max(m.service_area_size), max(m.service_area_population), sum(m.scene_responses), sum(m.total_responses), sum(m.transport_volume),
         sum(m.patient_contact_volume), sum(m.billable_calls), 'DEMO annual statistics, calculated from the monthly reports of 2025'
  from transfuser.agency a join transfuser.agency_monthly_report m on m.agency_id = a.id and m.report_year = 2025
  where a.is_demo group by a.id;
