// Walks through the demo in a real (headless) browser: the same steps as the morning demo checklist.
// Run inside the Playwright container; see tests/ui-demo.sh.
import fs from 'node:fs';
import { chromium } from 'playwright';

const env = Object.fromEntries(fs.readFileSync('/repo/.env', 'utf8').split('\n')
  .filter(l => l && !l.startsWith('#') && l.includes('=')).map(l => [l.slice(0, l.indexOf('=')), l.slice(l.indexOf('=') + 1)]));
const WEB = env.PUBLIC_WEB_URL || `http://${env.PUBLIC_HOST}:${env.WEB_PORT}`;
const OUT = '/repo/tests/out';
let failed = 0;
const check = (name, ok) => { console.log(`${ok ? 'ok   ' : 'FAIL '} ${name}`); if (!ok) failed++; };

const browser = await chromium.launch();
const errors = [];

async function signIn(username, password = env.DEMO_PASSWORD) {
  const context = await browser.newContext({ viewport: { width: 1380, height: 900 }, acceptDownloads: true });
  const page = await context.newPage();
  page.on('pageerror', e => errors.push(`${username}: ${e.message}`));
  await page.goto(`${WEB}/login`);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await page.locator('#username').fill(username);
  await page.locator('#password').fill(password);
  await page.locator('#kc-login').click();
  if (password === env.DEMO_PASSWORD) await page.waitForURL(`${WEB}/`);
  return { context, page };
}
const field = (page, label) => page.locator(`[aria-label="${label}"]`);
// A date and a 24-hour time, typed the way a medic would: 2026-11-12 and 1030.
const setTime = async (page, label, date, time, nth = 0) => {
  await page.locator(`[aria-label="${label} date"]`).nth(nth).fill(date);
  await field(page, label).nth(nth).fill(time);
  await field(page, label).nth(nth).blur();
};
const stamp = Date.now().toString().slice(-6);
const PCR = `DEMO-PCR-UI-${stamp}`;
const NEW_USER = `demo-ui-${stamp}`;
const NEW_PASSWORD = `Demo-Ui-${stamp}-9!`;
let temporaryPassword = '';

// 1. Admin: the admin menu lists the DEMO agencies and hospitals, and grants can be changed.
{
  const { context, page } = await signIn('demo-admin');
  await page.goto(`${WEB}/admin`);
  const text = await page.locator('main').innerText();
  check('Admin menu lists the DEMO agencies', text.includes('DEMO Alpha County EMS') && text.includes('DEMO Bravo Fire Rescue'));
  check('Admin menu lists the DEMO hospitals', text.includes('DEMO Xray Regional Medical Center') && text.includes('DEMO Zulu Trauma Center'));
  await page.screenshot({ path: `${OUT}/1-admin.png`, fullPage: true });
  check('Admin menu shows no real agency or hospital to a demo Admin', !text.includes('Atrium Health') && !text.includes('Emory'));
  await page.goto(`${WEB}/admin/import`);
  await page.locator('details[data-file="response"] summary').click();
  check('Admin: the import guide lists the 11 files with their columns', await page.locator('details[data-file]').count() === 11 && /eRecord\.01/.test(await page.locator('details[data-file="response"]').innerText()));
  await page.goto(`${WEB}/admin/codes`);
  check('Admin: the codes outside the lists page opens', (await page.locator('main').innerText()).includes('Codes outside the lists'));
  await page.goto(`${WEB}/admin`);

  // 1b. The user portal: roles, a new user with a temporary password, edit, require a password change.
  await page.getByRole('link', { name: 'Manage users' }).click();
  await page.waitForURL(`${WEB}/users`);
  const row = page.locator('tr[data-username="demo-nogrant"]');
  await row.locator('select[aria-label="Role for demo-nogrant"]').selectOption('ems_read_only');
  await row.locator('select[aria-label="EMS agency"]').selectOption({ label: 'DEMO Bravo Fire Rescue' });
  await row.getByRole('button', { name: 'Add' }).click();
  await row.locator('li', { hasText: 'EMS Read Only · DEMO Bravo Fire Rescue' }).waitFor();
  check('Admin gives a role in the user portal', true);
  await row.getByRole('button', { name: 'remove', exact: true }).click();
  await row.getByText('No roles yet').waitFor();
  check('Admin takes the role away again', true);
  check('The portal states the password rules', /At least 12 characters/.test(await page.locator('main').innerText()));
  const form = page.locator('form.card');
  for (const [label, value] of [['Username', NEW_USER], ['First name', 'DEMO'], ['Last name', 'Portal User'], ['Email', `${NEW_USER}@example.invalid`], ['Phone', '000-000-0277']]) {
    await form.locator('label.field', { hasText: label }).locator('input').fill(value);
  }
  await form.getByRole('button', { name: 'Add user' }).click();
  const secret = page.locator('[data-testid="temporary-password"] code');
  await secret.waitFor();
  temporaryPassword = await secret.innerText();
  check('Admin adds a user and is shown a temporary password once', temporaryPassword.length >= 12);
  const added = page.locator(`tr[data-username="${NEW_USER}"]`);
  check('The new user is listed with name, email, phone and a pending password change',
    /DEMO Portal User/.test(await added.innerText()) && /000-000-0277/.test(await added.innerText()) && /Password change required/.test(await added.innerText()));
  await added.getByRole('button', { name: 'Edit' }).click();
  await added.locator('input[aria-label="Phone"]').fill('000-000-0288');
  await added.getByRole('button', { name: 'Save' }).click();
  await added.getByText('000-000-0288').waitFor();
  check('Admin edits the phone number of a user', true);
  await added.locator(`select[aria-label="Role for ${NEW_USER}"]`).selectOption('all_ems_read_only');
  await added.getByRole('button', { name: 'Add' }).click();
  await added.locator('li', { hasText: 'All EMS Read Only' }).waitFor();
  await page.screenshot({ path: `${OUT}/1b-users.png`, fullPage: true });
  await page.goto(`${WEB}/agencies/new`);
  await field(page, 'EMS Agency State').waitFor();
  check('Admin opens the add-agency form', await page.getByRole('button', { name: 'Save' }).isVisible());
  // A new EMS response offers only agencies with a prehospital blood program (the third demo agency has none).
  await page.goto(`${WEB}/responses/new`);
  await field(page, 'EMS agency').waitFor();
  const offered = (await field(page, 'EMS agency').locator('option').allInnerTexts()).filter(a => a !== 'Select…');
  check('A new EMS response offers only agencies with a PHBT program', offered.length === 2 && offered.every(a => !/Charlie/.test(a)), offered.join(', '));
  await context.close();
}

// 2. EMS Data Entry: create an EMS response with two transfusions, and find it in the registry.
{
  const { context, page } = await signIn('demo-ems-entry');
  await page.goto(`${WEB}/responses/new`);
  await field(page, 'EMS agency').waitFor();
  const agencies = await field(page, 'EMS agency').locator('option').allInnerTexts();
  check('EMS Data Entry can pick only its own agency', agencies.filter(a => a !== 'Select…').length === 1 && agencies.some(a => a.startsWith('DEMO Alpha')));
  await field(page, 'EMS agency').selectOption({ index: 1 });
  await setTime(page, 'Unit Notified by Dispatch Date/Time', '2026-11-12', '2230');
  check('Times are typed on a 24-hour clock: 2230 becomes 22:30', await field(page, 'Unit Notified by Dispatch Date/Time').inputValue() === '22:30');
  check('The form says which local time zone it uses', /Times are local time on a 24-hour clock in/.test(await page.locator('form.doc').innerText()));
  await page.locator('fieldset.phi label.field', { hasText: 'Patient Care Report Number' }).locator('input').fill(PCR);
  await page.locator('fieldset.phi label.field', { hasText: 'Incident Number' }).locator('input').fill(`DEMO-INC-UI-${stamp}`);
  // Every NEMSIS eTimes element has a field.
  const times = ['PSAP Call', 'Dispatch Notified', 'Unit Notified by Dispatch', 'Dispatch Acknowledged', 'Unit En Route', 'Unit Arrived at Staging Area', 'Unit Arrived on Scene',
    'Arrived at Patient', 'Transfer of EMS Patient Care', 'Unit Left Scene', 'Arrival at Destination Landing Area', 'Patient Arrived at Destination', 'Destination Patient Transfer of Care',
    'Unit Back in Service', 'Unit Canceled', 'Unit Back at Home Location', 'EMS Call Completed'];
  const missing = [];
  for (const t of times) if (await field(page, `${t} Date/Time`).count() !== 1) missing.push(t);
  check('All 17 eTimes date/times are on the EMS form', missing.length === 0 && new Set((await page.locator('form.doc').innerText()).match(/eTimes\.\d\d/g)).size === 17);
  // Weight: kilograms or pounds, each working out the other.
  await field(page, 'Estimated Body Weight in Kilograms (pounds)').fill('220');
  check('Typing pounds works out kilograms', await field(page, 'Estimated Body Weight in Kilograms').inputValue() === '99.8');
  await field(page, 'Estimated Body Weight in Kilograms').fill('80');
  check('Typing kilograms works out pounds', await field(page, 'Estimated Body Weight in Kilograms (pounds)').inputValue() === '176.4');
  // Vital signs: the three parts of the Glasgow Coma Score add up to the total.
  await page.getByRole('button', { name: 'Add vital sign' }).click();
  await setTime(page, 'Date/Time Vital Signs Taken', '2026-11-12', '2245');
  await field(page, 'Glasgow Coma Score-Eye').fill('3');
  await field(page, 'Glasgow Coma Score-Verbal').fill('4');
  await field(page, 'Glasgow Coma Score-Motor').fill('5');
  check('The eye, verbal and motor scores of the GCS add up to the total', await field(page, 'Total Glasgow Coma Score').inputValue() === '12');
  // Cardiac arrest: one click records that there was none.
  await page.getByRole('button', { name: 'No cardiac arrest' }).click();
  const arrest = page.locator('fieldset', { hasText: 'Cardiac arrest' }).last();
  check('"No cardiac arrest" records the answer and asks nothing more', await field(page, 'Cardiac Arrest').evaluate(el => el.selectedOptions[0].textContent) === 'No'
    && await arrest.locator('.child label.field').count() === 1);
  for (let i = 0; i < 2; i++) {
    await page.getByRole('button', { name: 'Add transfusion' }).click();
    await setTime(page, 'Transfusion started', '2026-11-12', `225${i}`, i);
    await field(page, 'Blood product').nth(i).selectOption(i === 0 ? '33389009' : '116861002');
  }
  // More than one complication can be ticked for a unit.
  const unit = page.locator('fieldset', { hasText: 'Blood products transfused' }).locator('.child').first();
  await unit.getByLabel('Itching').check();
  await unit.getByLabel('Urticaria').check();
  await page.screenshot({ path: `${OUT}/2-new-response.png`, fullPage: true });
  await page.getByRole('button', { name: 'Save', exact: true }).click();
  await page.waitForURL(/\/responses\/[0-9a-f-]{36}/);
  await field(page, 'Transfusion started').first().waitFor();
  check('The response is saved with two transfusion rows', await field(page, 'Transfusion started').count() === 2);
  const savedUnit = page.locator('fieldset', { hasText: 'Blood products transfused' }).locator('.child').first();
  check('Both complications of the unit are saved', await savedUnit.getByLabel('Itching').isChecked() && await savedUnit.getByLabel('Urticaria').isChecked() && !(await savedUnit.getByLabel('Nausea').isChecked()));
  check('The weight, the GCS scores and "No cardiac arrest" are saved', await field(page, 'Estimated Body Weight in Kilograms').inputValue() === '80'
    && await field(page, 'Glasgow Coma Score-Motor').inputValue() === '5' && await field(page, 'Total Glasgow Coma Score').inputValue() === '12'
    && await field(page, 'Cardiac Arrest').evaluate(el => el.selectedOptions[0].textContent) === 'No');
  const procedures = await field(page, 'Procedure').evaluateAll(els => els.map(e => e.value));
  check('The transfusion procedure (116859006) was added with it', procedures.includes('116859006'));
  check('The entered PCR number is shown to the Data Entry user', await page.locator('fieldset.phi label.field', { hasText: 'Patient Care Report Number' }).locator('input').inputValue() === PCR);
  check('The saved PCR has a registry number', /Registry # TFR-\d{4}-\d{6}/.test(await page.locator('p.registry').innerText()));
  check('The identifier fields say what each number covers', /every unit and every patient of this agency/.test(await page.locator('fieldset.phi').innerText()));
  check('The saved time comes back as 22:30 local time', await field(page, 'Unit Notified by Dispatch Date/Time').inputValue() === '22:30'
    && await page.locator('[aria-label="Unit Notified by Dispatch Date/Time date"]').inputValue() === '2026-11-12');
  await page.goto(`${WEB}/responses`);
  const registryText = await page.locator('main').innerText();
  check('The new response appears in the registry', registryText.includes(PCR));
  check('The registry shows 24-hour local times, no AM or PM', registryText.includes('2026-11-12 22:30') && !/\d\s?[AP]M\b/.test(registryText));
  await page.screenshot({ path: `${OUT}/3-registry-data-entry.png`, fullPage: true });

  // 2b. Link PCRs: find another agency's PCR by its number, link it, see the master record, unlink it again.
  page.on('dialog', d => d.accept());
  await page.goto(`${WEB}/link`);
  await page.locator('tr', { hasText: PCR }).getByRole('link', { name: 'Link…' }).click();
  await page.waitForURL(/\/responses\/[0-9a-f-]{36}\/links/);
  await page.getByRole('heading', { name: 'Find PCRs to link' }).waitFor();
  await page.locator('form.inline-form input').fill('DEMO-PCR-0040');
  await page.getByRole('button', { name: 'Search' }).click();
  const candidate = page.locator('table.list').last().locator('tbody tr', { hasText: 'DEMO Bravo Fire Rescue' });
  await candidate.waitFor();
  check('The linking menu finds another agency\'s PCR by its number, without showing identifiers', !/DEMO-PCR-0040/.test(await candidate.innerText()));
  await candidate.getByRole('button', { name: 'Link' }).click();
  const linkedTable = page.locator('table.list').first();
  await linkedTable.locator('tbody tr', { hasText: 'DEMO Bravo Fire Rescue' }).waitFor();
  check('The two PCRs are linked to one patient', await linkedTable.locator('tbody tr').count() >= 2);
  check('One PCR is marked as the master record', await linkedTable.getByText('Master record').count() === 1);
  await page.screenshot({ path: `${OUT}/3b-link-pcrs.png`, fullPage: true });
  await linkedTable.locator('tbody tr', { hasText: 'This PCR' }).getByRole('button', { name: 'Unlink' }).click();
  await page.locator('table.list').first().locator('tbody tr', { hasText: 'DEMO Bravo Fire Rescue' }).waitFor({ state: 'detached' });
  check('Unlinking gives the PCR its own patient again', await page.locator('table.list').first().locator('tbody tr').count() === 1);

  // 2c. Theme: dark by default, light on request, remembered.
  check('Dark mode is the default', await page.evaluate(() => document.documentElement.dataset.theme !== 'light'));
  await page.goto(`${WEB}/responses`);
  await page.screenshot({ path: `${OUT}/3c-registry-dark.png` });
  await page.getByRole('button', { name: 'Switch between dark and light mode' }).click();
  check('The toggle switches to light mode', await page.evaluate(() => document.documentElement.dataset.theme === 'light'));
  await page.reload();
  check('The chosen mode is remembered', await page.evaluate(() => document.documentElement.dataset.theme === 'light'));
  await page.screenshot({ path: `${OUT}/3d-registry-light.png` });
  await context.close();
}

// 2d. Agency Admin: the state is a list, the agency has a time zone, and a supplier can be requested.
{
  const { context, page } = await signIn('demo-agency-admin');
  await page.goto(`${WEB}/agencies`);
  await page.getByRole('link', { name: 'DEMO Alpha County EMS' }).click();
  await field(page, 'EMS Agency State').waitFor();
  check('The agency state is a list of states, not free text', await field(page, 'EMS Agency State').evaluate(el => el.tagName === 'SELECT' && el.options.length > 50 && el.selectedOptions[0].textContent.includes('Georgia')));
  check('The agency form has the medical director email and phone, and the time zone',
    await field(page, 'Medical director email').count() === 1 && await field(page, 'Medical director phone').count() === 1 && await field(page, 'EMS Agency Time Zone').count() === 1);
  await page.goto(`${WEB}/suppliers`);
  check('The supplier list shows type, ISBT 128 facility number and FDA identifier', /Community or regional blood center/.test(await page.locator('main').innerText()) && /D0001/.test(await page.locator('main').innerText()));
  await page.getByRole('link', { name: 'Request a supplier' }).click();
  await field(page, 'Supplier name').fill(`DEMO UI Blood Bank ${stamp}`);
  await field(page, 'Supplier type').selectOption('hospital_blood_bank');
  await page.getByRole('button', { name: 'Save', exact: true }).click();
  await page.waitForURL(/\/suppliers\/[0-9a-f-]{36}/);
  await page.goto(`${WEB}/suppliers`);
  check('An Agency Admin\'s supplier request waits for an Admin', (await page.locator('main').innerText()).includes(`DEMO UI Blood Bank ${stamp}`) && /Requests waiting for an Admin/.test(await page.locator('main').innerText()));
  await page.goto(`${WEB}/program`);
  await page.locator('table.list').nth(1).locator('tbody tr a').first().click();
  await page.getByText('Counted from the PCRs for this month').waitFor();
  check('The monthly form shows units and patients counted from the PCRs and does not ask for them',
    /patients transfused/.test(await page.locator('main').innerText()) && await field(page, 'Patients transfused').count() === 0);
  await page.getByText('Carried over from last month').first().waitFor();
  const inventory = await page.locator('fieldset', { hasText: 'Blood inventory' }).innerText();
  check('The monthly form asks for the count on hand at the start of the month, not at the end',
    await field(page, 'On hand at the start of the month').count() >= 1 && await field(page, 'On hand at the end of the month').count() === 0);
  check('The count entered by hand is compared with the carry-over from last month', /Matches/.test(inventory) && /Differs by \+1/.test(inventory));
  await page.screenshot({ path: `${OUT}/3e-monthly-carry-over.png`, fullPage: true });
  await page.goto(`${WEB}/users`);
  const mine = await page.locator('table.users').innerText();
  check('An Agency Admin sees the users of the agency, and can require a password change but not edit them',
    /demo-ems-entry/.test(mine) && !/demo-hosp-entry/.test(mine) && await page.getByRole('button', { name: 'Require password change' }).count() > 0
    && await page.getByRole('button', { name: 'Edit' }).count() === 0 && await page.getByRole('button', { name: 'Add user' }).count() === 0);
  await context.close();
}
{
  const { context, page } = await signIn('demo-admin');
  await page.goto(`${WEB}/suppliers`);
  const row = page.locator('tr', { hasText: `DEMO UI Blood Bank ${stamp}` });
  await row.getByRole('button', { name: 'Approve' }).click();
  await page.locator('table.list').last().locator('tr', { hasText: `DEMO UI Blood Bank ${stamp}` }).waitFor();
  check('The Admin approves the supplier request', true);
  await page.goto(`${WEB}/program/annual/new`);
  await field(page, 'EMS agency').selectOption({ label: 'DEMO Alpha County EMS (GA)' });
  await field(page, 'Statistical calendar year').fill(String(new Date().getFullYear() - 1));
  await page.getByRole('button', { name: 'Calculate from the monthly reports' }).click();
  await page.getByText('Filled in from the twelve monthly reports').waitFor();
  check('The annual form is filled in from the twelve monthly reports', Number(await field(page, 'EMS patient transport volume per year').inputValue()) > 1000);
  await context.close();
}

// 3. Read Only: no identifier is visible anywhere.
{
  const { context, page } = await signIn('demo-all-read');
  await page.goto(`${WEB}/responses`);
  const list = await page.content();
  check('Read Only sees the registry', (await page.locator('table.list tbody tr').count()) > 10);
  check('Read Only sees no PCR or incident number in the registry', !/DEMO-(PCR|INC)/.test(list) && !list.includes('PCR number'));
  check('Read Only sees the registry number of each patient', (list.match(/TFR-\d{4}-\d{6}/g) ?? []).length > 10);
  await page.locator('table.list tbody tr a').first().click();
  await page.waitForURL(/\/responses\/[0-9a-f-]{36}/);
  await field(page, 'EMS agency').waitFor();
  const one = await page.content();
  check('Read Only opens a response without the identifier block', !one.includes('Identifiers (PHI)') && !/DEMO-(PCR|INC|RSP)/.test(one));
  check('Read Only cannot edit, save or link', (await page.getByRole('button', { name: 'Save', exact: true }).count()) === 0 && await field(page, 'EMS agency').isDisabled() && (await page.getByRole('link', { name: 'Link PCRs' }).count()) === 0);
  await page.goto(`${WEB}/followups`);
  check('Read Only sees no MRN in hospital follow-up', !/DEMO-MRN/.test(await page.content()));
  await page.screenshot({ path: `${OUT}/4-read-only.png`, fullPage: true });

  // 4. Dashboard and report, for the same Read Only user.
  await page.goto(`${WEB}/reports`);
  const [dash] = await Promise.all([context.waitForEvent('page'), page.getByRole('button', { name: 'Open the dashboard' }).click()]);
  // A map tile that cannot be fetched (the test machine may not reach OpenStreetMap) is reported by the map library as a page error.
  dash.on('pageerror', e => { if (!/^Mapbox error/.test(e.message)) errors.push(`dashboard: ${e.message}`); });
  const tab = name => dash.locator('.navbar a.nav-link', { hasText: name }).click();
  const open = async title => {            // open a launcher card full screen and wait for its chart
    const card = dash.locator('.launcher-card', { has: dash.locator('.launcher-title', { hasText: title }) }).first();
    await card.locator('.launcher-body').click();
    await dash.locator(".launcher-card[data-full-screen='true']").waitFor();
    return dash.locator(".launcher-card[data-full-screen='true']");
  };
  const close = () => dash.locator(".launcher-card[data-full-screen='true'] .btn-exit-card").click();

  await dash.locator('#kpi_total_patients').filter({ hasText: /^\d+$/ }).waitFor({ timeout: 60000 });
  const patients = Number(await dash.locator('#kpi_total_patients').innerText());
  check('The dashboard shows the patient count and KPIs for the demo data', patients > 20 && /min/.test(await dash.locator('#kpi_median_time').innerText())
    && /%/.test(await dash.locator('#kpi_hcc_rate').innerText()));
  await dash.setViewportSize({ width: 1500, height: 1500 });
  await dash.waitForTimeout(1500);
  await dash.screenshot({ path: `${OUT}/5-dashboard-summary.png` });
  await dash.setViewportSize({ width: 1500, height: 950 });

  await dash.locator('.launcher-stat .stat-value').first().waitFor({ timeout: 30000 });
  const stats = await dash.locator('.launcher-stat .stat-value').allInnerTexts();
  check('Each executive summary tile shows its key figure under the icon', stats.length >= 6 && stats.slice(0, 6).every(t => /\d/.test(t)) && /min/.test(stats[0]));
  check('The key figure sits between the icon and the title', await dash.locator('.launcher-card').first().evaluate(c => { const y = sel => c.querySelector(sel).getBoundingClientRect().top;
    return y('.launcher-icon') < y('.launcher-stat') && y('.launcher-stat') < y('.launcher-title'); }));
  let full = await open('Transfusion Timelines');
  await full.locator('.js-plotly-plot .plot-container').waitFor({ timeout: 30000 });
  check('A launcher card opens an interactive chart full screen', await full.locator('.js-plotly-plot .boxlayer .trace').count() >= 2);
  await dash.waitForTimeout(600);
  await dash.screenshot({ path: `${OUT}/5b-dashboard-timelines.png` });
  await close();

  await tab('Clinical & Shock Analysis');
  full = await open('Heart Rate vs. SBP Physiological Mapping');
  await full.locator('.js-plotly-plot .plot-container').waitFor({ timeout: 30000 });
  check('The HR vs. SBP cohort map plots the patients', await full.locator('.js-plotly-plot .scatterlayer .point').count() > 20);
  await dash.waitForTimeout(600);
  await dash.screenshot({ path: `${OUT}/5c-dashboard-cohorts.png` });
  await close();

  await tab('Demographics & Injury Profile');
  full = await open('Clinical Etiology: Trauma vs. Medical Split');
  await full.locator('.js-plotly-plot .pielayer .slice').first().waitFor({ timeout: 30000 });
  check('The trauma vs. medical chart is drawn', await full.locator('.js-plotly-plot .pielayer .slice').count() === 2);
  await close();

  await tab('Program Measures');
  check('Program measures: six tiles, none of them a SEMSTAR metric', await dash.locator('.tab-pane[data-value="Program Measures"] .launcher-card').count() === 6);
  full = await open('Blood Stewardship');
  await full.locator('.js-plotly-plot .plot-container').waitFor({ timeout: 30000 });
  check('The blood stewardship chart plots a line for the months with figures', await full.locator('.js-plotly-plot .scatterlayer .trace').count() >= 1);
  await close();
  full = await open('PHBT per Transport');
  await full.locator('.js-plotly-plot .plot-container').waitFor({ timeout: 30000 });
  check('The PHBT per transport chart is drawn', await full.locator('.js-plotly-plot .scatterlayer .trace').count() >= 1);
  await close();
  await dash.locator('#measure_table table').waitFor({ timeout: 30000 });
  check('The measures table lists the six measures', /PHBT per 911 call/i.test(await dash.locator('#measure_table').innerText()) && /Blood stewardship/i.test(await dash.locator('#measure_table').innerText()));

  await tab('Geospatial Heat Map');
  const mapPane = dash.locator('.tab-pane[data-value="Geospatial Heat Map"]');
  await mapPane.locator('.js-plotly-plot .mapboxgl-canvas').waitFor({ timeout: 45000 });
  check('The heat map opens full size on its page, with no tile to click first', await mapPane.locator('.launcher-card').count() === 0
    && await mapPane.locator('.js-plotly-plot').evaluate(el => el.getBoundingClientRect().height >= 500));
  check('The heat map is drawn from scene ZIP codes', await mapPane.locator('.js-plotly-plot .mapboxgl-canvas').count() === 1);
  await dash.waitForTimeout(5000);
  await dash.screenshot({ path: `${OUT}/5d-dashboard-map.png` });

  await tab('Case Registry');
  const reg = dash.locator('.tab-pane[data-value="Case Registry"]');
  await reg.locator('table.dataTable tbody tr').first().waitFor({ timeout: 30000 });
  check('The case registry opens directly on its page', await reg.locator('.launcher-card').count() === 0);
  check('The case registry lists patients with sorting and paging', await reg.locator('table.dataTable tbody tr').count() === 10 && /Showing 1 to 10/.test(await reg.innerText()));
  check('The dashboard shows no identifiers', !/DEMO-(PCR|INC|MRN)/.test(await dash.content()));
  const [csv] = await Promise.all([dash.waitForEvent('download', { timeout: 60000 }), reg.locator('#download_registry').click()]);
  await csv.saveAs(`${OUT}/registry.csv`);
  const csvText = fs.readFileSync(`${OUT}/registry.csv`, 'utf8');
  check('The filtered registry downloads as CSV, with scene ZIP codes and without identifiers',
    csvText.split('\n').length > patients && /"SceneZIP"/.test(csvText) && /"30253"|"30281"|"30233"/.test(csvText) && !/DEMO-(PCR|INC|MRN)/.test(csvText));
  check('Patients are labelled with their registry number in the dashboard and the export', /"TFR-\d{4}-\d{6}"/.test(csvText) && /TFR-\d{4}-\d{6}/.test(await reg.innerText()));
  await dash.screenshot({ path: `${OUT}/5e-dashboard-registry.png` });

  await tab('Hospital Outcomes');
  full = await open('Survival After Hospital Arrival');
  await full.locator('.js-plotly-plot .barlayer .point').first().waitFor({ timeout: 30000 });
  check('Hospital outcomes are charted from the follow-up records', await full.locator('.js-plotly-plot .barlayer .point').count() === 5);
  await close();

  // Filters: one agency only.
  await dash.locator('#filter_agency').selectOption({ label: 'DEMO Alpha County EMS' });
  await dash.waitForFunction(n => Number(document.querySelector('#kpi_total_patients')?.textContent) < n, patients, { timeout: 30000 });
  check('The agency filter narrows every figure', Number(await dash.locator('#kpi_total_patients').innerText()) < patients);

  await tab('Demographics & Injury Profile');
  full = await open('Time of Day');
  // An hour without patients is a bar of no height, which is not "visible": wait for the bars to exist.
  await full.locator('.js-plotly-plot .barlayer .point').first().waitFor({ state: 'attached', timeout: 30000 });
  check('The time-of-day chart uses a 24-hour local clock', /23:00/.test(await full.innerText()) && !/\b[AP]M\b/.test(await full.innerText()));
  await close();

  await tab('SEMSTAR Framework Info');
  await dash.locator('#table_nemsis_mapping table.dataTable tbody tr').first().waitFor({ timeout: 30000 });
  check('The variable mapping lists all 168 SEMSTAR core and expanded metrics', /of 168 entries/.test(await dash.locator('#table_nemsis_mapping').innerText()));
  const framework = await dash.locator('.tab-pane[data-value="SEMSTAR Framework Info"]').innerText();
  check('The framework page links to the SEMSTAR paper and credits its authors', await dash.locator('#semstar_paper').getAttribute('href') === 'https://doi.org/10.1136/tsaco-2025-002217'
    && /Trauma Surgery & Acute Care Open/.test(framework) && /Matthew J Levy/.test(framework) && /Jon Krohmer/.test(framework));

  await tab('Stakeholder Reports');
  await dash.locator('#rep_scope').waitFor({ timeout: 30000 });
  await dash.locator('#rep_audience').selectOption('system');
  await dash.locator('#rep_period').selectOption('year');
  await dash.locator('#rep_preview').getByText('Annual report: All agencies').waitFor({ timeout: 30000 });
  await dash.locator('#rep_screen .report-screen').getByText('Blood inventory').waitFor({ timeout: 120000 });
  const screen = await dash.locator('#rep_screen .report-screen').innerText();
  check('The report is shown on screen, rendered from R Markdown', /Annual report: All agencies/.test(screen) && /On hand at start/.test(screen) && /Units per 1,000 transports/.test(screen)
    && await dash.locator('#rep_screen .report-screen img').count() >= 1 && !/DEMO-(PCR|INC|MRN)/.test(screen));
  await dash.locator('#rep_period').selectOption('month');
  await dash.locator('#rep_screen .report-screen').getByText('Monthly report: All agencies').waitFor({ timeout: 120000 });
  check('Choosing another period shows that report', true);
  await dash.locator('#rep_period').selectOption('custom');
  await dash.locator('#rep_from_month').selectOption('3'); await dash.locator('#rep_to_month').selectOption('10');
  await dash.locator('#rep_from_year').selectOption({ index: 0 }); await dash.locator('#rep_to_year').selectOption({ index: 0 });
  await dash.locator('#rep_screen .report-screen').getByText(/Report for the period: All agencies/).waitFor({ timeout: 120000 });
  await dash.locator('#rep_preview').getByText(/March to October/).waitFor({ timeout: 120000 });
  check('A report can cover any run of months', true);
  await dash.locator('#rep_period').selectOption('year');
  await dash.locator('#rep_screen .report-screen').getByText('Annual report: All agencies').waitFor({ timeout: 120000 });
  await dash.screenshot({ path: `${OUT}/5f-dashboard-reports.png`, fullPage: true });
  check('The export button is labelled Export PDF', /Export PDF/.test(await dash.locator('#rep_download').innerText()));
  check('The short report is the default and has no dashboard chart sections', /Short report/.test(screen) && !/Clinical and shock analysis/.test(screen));
  const [pdf] = await Promise.all([dash.waitForEvent('download', { timeout: 180000 }), dash.locator('#rep_download').click()]);
  await pdf.saveAs(`${OUT}/stakeholder-report.pdf`);
  check('The report exports as a PDF with the chosen scope and period',
    fs.readFileSync(`${OUT}/stakeholder-report.pdf`).subarray(0, 5).toString() === '%PDF-' && /All-agencies/.test(pdf.suggestedFilename()) && /_Short\.pdf$/.test(pdf.suggestedFilename()));
  // The full report: the short report plus the charts of the dashboard, section by section.
  await dash.locator('input[name="rep_kind"][value="full"]').check();
  await dash.locator('#rep_screen .report-screen').getByRole('heading', { name: 'Demographics and injury profile' }).waitFor({ timeout: 180000 });
  const fullScreen = await dash.locator('#rep_screen .report-screen').innerText();
  check('The full report adds the dashboard charts, section by section', ['Executive summary charts', 'Clinical and shock analysis', 'Demographics and injury profile', 'Scene locations', 'Hospital outcome charts']
    .every(t => fullScreen.includes(t)) && await dash.locator('#rep_screen .report-screen img').count() >= 20);
  await dash.locator('input[name="rep_sections"][value="map"]').uncheck();
  await dash.locator('#rep_screen .report-screen').getByRole('heading', { name: 'Scene locations', exact: true }).waitFor({ state: 'detached', timeout: 180000 });
  check('A chart section can be turned off', /Clinical and shock analysis/.test(await dash.locator('#rep_screen .report-screen').innerText()));
  const [fullPdf] = await Promise.all([dash.waitForEvent('download', { timeout: 240000 }), dash.locator('#rep_download').click()]);
  await fullPdf.saveAs(`${OUT}/stakeholder-report-full.pdf`);
  check('The full report exports as a PDF', fs.readFileSync(`${OUT}/stakeholder-report-full.pdf`).subarray(0, 5).toString() === '%PDF-' && /_Full\.pdf$/.test(fullPdf.suggestedFilename())
    && fs.statSync(`${OUT}/stakeholder-report-full.pdf`).size > fs.statSync(`${OUT}/stakeholder-report.pdf`).size);
  await dash.locator('input[name="rep_kind"][value="short"]').check();

  await tab('SEMSTAR Metrics');
  await dash.locator('#metrics').getByText('Patients transfused before hospital arrival').waitFor({ timeout: 30000 });
  await dash.locator('a.nav-link', { hasText: 'Expanded metrics' }).click();
  await dash.getByText('Blood given by intraosseous route').waitFor({ timeout: 30000 });
  check('The SEMSTAR expanded metrics are on the dashboard', /Anticoagulation/.test(await dash.locator('#metrics_expanded').innerText()) && /Not collected/.test(await dash.locator('#metrics_expanded').innerText()));
  check('The expanded metrics page has the download button too', /Download core & expanded metrics \(PDF\)/.test(await dash.locator('#report_expanded').innerText()));
  const [expandedPdf] = await Promise.all([dash.waitForEvent('download', { timeout: 240000 }), dash.locator('#report_expanded').click()]);
  await expandedPdf.saveAs(`${OUT}/semstar-metrics-report.pdf`);
  check('The core and expanded metrics download as one PDF from the expanded metrics page',
    fs.readFileSync(`${OUT}/semstar-metrics-report.pdf`).subarray(0, 5).toString() === '%PDF-' && /Core_and_Expanded_Metrics.*\.pdf$/.test(expandedPdf.suggestedFilename()));
  await dash.locator('a.nav-link', { hasText: 'Core metrics' }).click();
  const [download] = await Promise.all([dash.waitForEvent('download', { timeout: 240000 }), dash.locator('#report').click()]);
  check('The same PDF downloads from the core metrics page: no report is exported as HTML', /\.pdf$/.test(download.suggestedFilename()));
  await context.close();
}

// 5. Hospital Data Entry: a new follow-up from the pick lists. Sign-out really signs out.
{
  const { context, page } = await signIn('demo-hosp-entry');
  page.on('dialog', d => d.accept());
  await page.goto(`${WEB}/followups/new`);
  const hospital = page.locator('select[aria-label="Hospital"]'), incident = page.locator('select[aria-label="Incident number"]'), pcr = page.locator('select[aria-label="PCR number"]');
  await incident.locator('option').nth(1).waitFor({ state: 'attached' });
  check('The hospital, incident number and PCR number are pick lists', await page.locator('.card input[type=text]').count() === 0
    && /DEMO Xray/.test(await hospital.locator('option:checked').innerText()) && await pcr.isDisabled());
  const incidents = await incident.locator('option').allInnerTexts();
  check('Only hospitals with a patient waiting are offered', (await hospital.locator('option').allInnerTexts()).filter(t => t !== 'Select…').every(t => /\d+ waiting/.test(t)));
  check('The incident numbers are those of patients brought to this hospital', incidents.length > 2 && incidents.slice(1).every(t => /^DEMO-INC-/.test(t)));
  await incident.selectOption({ index: 1 });
  await page.getByText(/Registry # TFR-\d{4}-\d{6}/).waitFor();
  check('Choosing the incident number narrows the PCR numbers to that incident', await pcr.locator('option').count() === 2 && /^DEMO-PCR-/.test(await pcr.locator('option:checked').innerText()));
  const ids = page.locator('fieldset.phi');
  check('The form opens with the incident and PCR number filled in and locked',
    await ids.locator('label.field', { hasText: 'Incident Number' }).locator('input').isDisabled() && /^DEMO-PCR-/.test(await ids.locator('label.field', { hasText: 'Patient Care Report Number' }).locator('input').inputValue()));
  await page.screenshot({ path: `${OUT}/6-followup-new.png`, fullPage: true });
  check('The hospital form has the medical record number and the chart number, and says what each covers',
    /This patient, every encounter at the hospital/.test(await ids.innerText()) && /This patient, this encounter/.test(await ids.innerText()));
  await ids.locator('label.field', { hasText: 'MRN' }).locator('input').fill(`DEMO-MRN-UI-${stamp}`);
  await ids.locator('label.field', { hasText: 'CSN' }).locator('input').fill(`DEMO-CSN-UI-${stamp}`);
  await page.getByRole('button', { name: 'Save', exact: true }).click();
  await page.waitForURL(/\/followups\/[0-9a-f-]{36}/);
  await page.getByText(/Registry # TFR-\d{4}-\d{6}/).waitFor();
  check('The follow-up is saved for the chosen patient and shows the registry number', true);
  check('The MRN and the chart number are saved', await page.locator('fieldset.phi label.field', { hasText: 'CSN' }).locator('input').inputValue() === `DEMO-CSN-UI-${stamp}`
    && await page.locator('fieldset.phi label.field', { hasText: 'MRN' }).locator('input').inputValue() === `DEMO-MRN-UI-${stamp}`);
  await page.getByRole('button', { name: 'Delete' }).click();
  await page.waitForURL(`${WEB}/followups`);
  check('Hospital Data Entry sees follow-up records with MRN', /DEMO-MRN/.test(await page.content()));
  await page.getByRole('link', { name: 'Sign out' }).click();
  await page.waitForURL(`${WEB}/login`);
  await page.goto(`${WEB}/responses`);
  check('After sign-out the application asks to sign in again', page.url().endsWith('/login'));
  await context.close();
}

// 6. The new user signs in with the temporary password, must choose a password that meets the rules, and is then
//    never removed: an Admin can only disable the account.
{
  const { context, page } = await signIn(NEW_USER, temporaryPassword);
  await page.locator('#password-new').waitFor();
  check('The first sign-in asks for a new password', true);
  await page.locator('#password-new').fill('tooshort');
  await page.locator('#password-confirm').fill('tooshort');
  await page.locator('[type=submit]').click();
  await page.locator('#password-new').waitFor();
  check('A password that breaks the rules is refused', /Invalid password/i.test(await page.locator('body').innerText()));
  await page.locator('#password-new').fill(NEW_PASSWORD);
  await page.locator('#password-confirm').fill(NEW_PASSWORD);
  await page.locator('[type=submit]').click();
  await page.waitForURL(`${WEB}/`);
  check('With a password that meets the rules the user is signed in, with the role the Admin gave', await page.locator('header nav').getByRole('link', { name: 'EMS responses' }).count() === 1
    && await page.locator('header nav').getByRole('link', { name: 'Users' }).count() === 0);
  // the mark after the build number
  await page.locator('footer button').click();
  check('The mark after the build number changes the display', await page.evaluate(() => document.documentElement.dataset.ui === 'lcars' && document.documentElement.dataset.alert === 'red' && getComputedStyle(document.body).backgroundColor === 'rgb(0, 0, 0)'));
  check('The display uses its own typeface', await page.evaluate(async () => { await document.fonts.load('20px Antonio'); return document.fonts.check('20px Antonio') && /^"?Antonio/.test(getComputedStyle(document.body).fontFamily); }));
  await page.goto(`${WEB}/responses`);
  await page.locator('table.list tbody tr').first().waitFor();
  await page.screenshot({ path: `${OUT}/7-display.png` });
  check('The display is remembered', await page.evaluate(() => document.documentElement.dataset.ui === 'lcars'));
  check('The display uses its palette', await page.evaluate(() => getComputedStyle(document.querySelector('table.list th')).backgroundColor === 'rgb(204, 34, 51)'));
  await page.locator('footer button').click();
  check('The mark changes it back', await page.evaluate(() => !document.documentElement.dataset.ui && !document.documentElement.dataset.alert));
  await context.close();
}
{
  const { context, page } = await signIn('demo-admin');
  page.on('dialog', d => d.accept());
  await page.goto(`${WEB}/users`);
  const row = page.locator(`tr[data-username="${NEW_USER}"]`);
  await row.waitFor();
  // A user a demo Admin adds is a demo user, and demo users can always be removed (a real user who has signed in never can: tests/import.sh).
  check('A user a demo Admin adds is a demo user', /Last sign-in/.test(await row.innerText()) && await row.locator('.tag.demo').count() === 1 && await row.getByRole('button', { name: 'Remove', exact: true }).count() === 1);
  await row.getByRole('button', { name: 'Require password change' }).click();
  await row.getByText('Password change required').waitFor();
  check('Admin requires a password change', true);
  await row.getByRole('button', { name: 'Disable' }).click();
  await row.getByText('Disabled').waitFor();
  check('Admin disables the account instead', true);
  await context.close();
  const blocked = await signIn(NEW_USER, NEW_PASSWORD);
  await blocked.page.waitForTimeout(1500);
  check('A disabled user cannot sign in', blocked.page.url().split('?')[0] !== `${WEB}/` && /Account is disabled|Invalid username or password/i.test(await blocked.page.locator('body').innerText()));
  await blocked.context.close();
}

// 7. Screen sizes: a phone, a tablet, a laptop, a desktop and a TV. No page is wider than the screen; a phone gets a menu button.
{
  const sizes = { phone: [390, 844, true], tablet: [820, 1180, true], laptop: [1366, 768, false], desktop: [1920, 1080, false], ultrawide: [2560, 1080, false], tv: [3840, 2160, false] };
  for (const [name, [w, h, touch]] of Object.entries(sizes)) {
    const context = await browser.newContext({ viewport: { width: w, height: h }, hasTouch: touch, isMobile: name === 'phone' });
    const page = await context.newPage();
    await page.goto(`${WEB}/login`); await page.getByRole('button', { name: 'Sign in' }).click();
    await page.locator('#username').fill('demo-admin'); await page.locator('#password').fill(env.DEMO_PASSWORD); await page.locator('#kc-login').click(); await page.waitForURL(`${WEB}/`);
    const resp = await (await page.request.get(`${WEB}/api/responses`)).json();
    const wide = [];
    for (const p of ['/', '/responses', `/responses/${resp[0].id}`, '/followups/new', '/users', '/link', '/admin', '/reports']) {
      await page.goto(`${WEB}${p}`, { waitUntil: 'networkidle' }); await page.waitForTimeout(300);
      if (await page.evaluate(() => document.documentElement.scrollWidth > innerWidth + 1)) wide.push(p);
    }
    check(`${name} (${w}x${h}): no page is wider than the screen`, wide.length === 0 && true);
    if (wide.length) console.log('   too wide:', wide.join(', '));
    if (name === 'phone') {
      await page.goto(`${WEB}/responses`);
      check('phone: the menu is a button, closed until it is tapped', await page.locator('.menu-toggle').isVisible() && !(await page.locator('header.top nav').isVisible()));
      await page.locator('.menu-toggle').tap(); 
      check('phone: tapping the button shows the menu, and a link in it closes it again', await page.locator('header.top nav').isVisible()
        && (await page.locator('header.top nav a', { hasText: 'Reports' }).tap(), await page.waitForURL(/\/reports/), !(await page.locator('header.top nav').isVisible())));
      await page.goto(`${WEB}/responses`);
      check('phone: a wide table scrolls inside the page', await page.evaluate(() => { const t = document.querySelector('table.list'); return t.scrollWidth > t.clientWidth; }));
      check('phone: buttons are big enough to touch', (await page.getByRole('link', { name: 'New EMS response' }).boundingBox()).height >= 40);
    }
    if (name === 'tv') check('tv: the page is scaled up to be read from a distance', await page.evaluate(() => parseFloat(getComputedStyle(document.documentElement).zoom) >= 1.5));
    if (name === 'ultrawide') check('ultrawide: the type is not enlarged, and the content uses the width', await page.evaluate(() => parseFloat(getComputedStyle(document.documentElement).zoom || '1') === 1
      && document.querySelector('main').getBoundingClientRect().width > 1800));
    await page.screenshot({ path: `${OUT}/8-${name}.png` });
    await context.close();
  }
}

{
  // Import PCRs: Data Entry uploads its own export, checks it, and imports it.
  const { context, page } = await signIn('demo-ems-entry');
  await page.goto(`${WEB}/import`);
  check('Data Entry: Import PCRs is in the menu', await page.locator('header nav').getByRole('link', { name: 'Import PCRs' }).count() === 1);
  const d = new Date(Date.now() - 86400000), p2 = n => String(n).padStart(2, '0');
  const t = `${p2(d.getMonth() + 1)}/${p2(d.getDate())}/${d.getFullYear()} 10:15:00`;
  const rec = `uitest${Date.now()}`;
  const response = `dAgency.01,dAgency.04,eRecord.01,eResponse.03,eResponse.04,eTimes.03\r\nDEMO-001,13,${rec},UI-INC-1,UI-RESP-1,${t}\r\n`;
  const vitals = `eRecord.01,eVitals.01,eVitals.06,eVitals.07,eVitals.10\r\n${rec},${t},92,60,118\r\n`;
  await page.locator('input[type=file]').setInputFiles([{ name: 'Export response.csv', mimeType: 'text/csv', buffer: Buffer.from(response) },
    { name: 'vitals export.csv', mimeType: 'text/csv', buffer: Buffer.from(vitals) }]);
  check('Each file is matched to its standard file by its name', await page.locator('select[aria-label="Import Export response.csv as"]').inputValue() === 'response'
    && await page.locator('select[aria-label="Import vitals export.csv as"]').inputValue() === 'vitals');
  await page.getByLabel('ePCR software (recorded with the PCR numbers)').fill('UI test ePCR');
  await page.getByRole('button', { name: '3. Check the files' }).click();
  await page.locator('[data-testid=import-preview]').waitFor({ timeout: 60000 });
  const preview = await page.locator('[data-testid=import-preview]').innerText();
  check('The check shows what the import would do', /1 new PCR would be added/.test(preview) && /1 Vitals/.test(preview), preview);
  await page.screenshot({ path: `${OUT}/9-import-preview.png`, fullPage: true });
  page.once('dialog', dlg => dlg.accept());
  await page.getByRole('button', { name: 'Import', exact: true }).click();
  await page.locator('[data-testid=import-done]').waitFor({ timeout: 60000 });
  const done = await page.locator('[data-testid=import-done]').innerText();
  check('The import runs, and the uploaded files are deleted', /1 new PCR was added/.test(done) && /files have been deleted/.test(done), done);
  await context.close();
}

check('No JavaScript errors in the browser', errors.length === 0);
if (errors.length) console.log(errors.join('\n'));
await browser.close();
console.log(failed ? `${failed} check(s) failed` : 'all browser checks passed');
process.exit(failed ? 1 : 0);
