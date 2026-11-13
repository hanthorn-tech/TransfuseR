// Walks through the demo in a real (headless) browser: the same steps as the morning demo checklist.
// Run inside the Playwright container; see tests/ui-demo.sh.
import fs from 'node:fs';
import { chromium } from 'playwright';

const env = Object.fromEntries(fs.readFileSync('/repo/.env', 'utf8').split('\n')
  .filter(l => l && !l.startsWith('#') && l.includes('=')).map(l => [l.slice(0, l.indexOf('=')), l.slice(l.indexOf('=') + 1)]));
const WEB = `http://${env.PUBLIC_HOST}:${env.WEB_PORT}`;
const OUT = '/repo/tests/out';
let failed = 0;
const check = (name, ok) => { console.log(`${ok ? 'ok   ' : 'FAIL '} ${name}`); if (!ok) failed++; };

const browser = await chromium.launch();
const errors = [];

async function signIn(username) {
  const context = await browser.newContext({ viewport: { width: 1380, height: 900 }, acceptDownloads: true });
  const page = await context.newPage();
  page.on('pageerror', e => errors.push(`${username}: ${e.message}`));
  await page.goto(`${WEB}/login`);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await page.locator('#username').fill(username);
  await page.locator('#password').fill(env.DUMMY_PASSWORD);
  await page.locator('#kc-login').click();
  await page.waitForURL(`${WEB}/`);
  return { context, page };
}
const field = (page, label) => page.locator(`[aria-label="${label}"]`);
const stamp = Date.now().toString().slice(-6);
const PCR = `DUMMY-PCR-UI-${stamp}`;

// 1. Admin: the admin menu lists the DUMMY agencies and hospitals, and grants can be changed.
{
  const { context, page } = await signIn('dummy-admin');
  await page.goto(`${WEB}/admin`);
  const text = await page.locator('main').innerText();
  check('Admin menu lists the DUMMY agencies', text.includes('DUMMY Alpha County EMS') && text.includes('DUMMY Bravo Fire Rescue'));
  check('Admin menu lists the DUMMY hospitals', text.includes('DUMMY Xray Regional Medical Center') && text.includes('DUMMY Zulu Trauma Center'));
  const row = page.locator('tr', { hasText: 'dummy-nogrant' });
  await row.locator('select[aria-label="Role"]').selectOption('ems_read_only');
  await row.locator('select[aria-label="EMS agency"]').selectOption({ label: 'DUMMY Bravo Fire Rescue' });
  await row.getByRole('button', { name: 'Add' }).click();
  await row.getByText('EMS Read Only · DUMMY Bravo Fire Rescue').waitFor();
  check('Admin adds a grant in the admin menu', true);
  await row.getByRole('button', { name: 'remove' }).click();
  await row.getByText('No grants').waitFor();
  check('Admin removes the grant again', true);
  await page.screenshot({ path: `${OUT}/1-admin.png`, fullPage: true });
  await page.goto(`${WEB}/agencies/new`);
  await field(page, 'EMS Agency State').waitFor();
  check('Admin opens the add-agency form', await page.getByRole('button', { name: 'Save' }).isVisible());
  await context.close();
}

// 2. EMS Data Entry: create an EMS response with two transfusions, and find it in the registry.
{
  const { context, page } = await signIn('dummy-ems-entry');
  await page.goto(`${WEB}/responses/new`);
  await field(page, 'EMS agency').waitFor();
  const agencies = await field(page, 'EMS agency').locator('option').allInnerTexts();
  check('EMS Data Entry can pick only its own agency', agencies.filter(a => a !== 'Select…').length === 1 && agencies.some(a => a.startsWith('DUMMY Alpha')));
  await field(page, 'EMS agency').selectOption({ index: 1 });
  await field(page, 'Unit Notified by Dispatch Date/Time').fill('2026-11-12T10:30');
  await field(page, 'Arrived at Destination Date/Time').fill('2026-11-12T11:15').catch(() => {});
  await page.locator('fieldset.phi label.field', { hasText: 'Patient Care Report Number' }).locator('input').fill(PCR);
  await page.locator('fieldset.phi label.field', { hasText: 'Incident Number' }).locator('input').fill(`DUMMY-INC-UI-${stamp}`);
  for (let i = 0; i < 2; i++) {
    await page.getByRole('button', { name: 'Add transfusion' }).click();
    await field(page, 'Transfusion started').nth(i).fill(`2026-11-12T10:5${i}`);
    await field(page, 'Blood product').nth(i).selectOption(i === 0 ? '33389009' : '116861002');
  }
  await page.screenshot({ path: `${OUT}/2-new-response.png`, fullPage: true });
  await page.getByRole('button', { name: 'Save', exact: true }).click();
  await page.waitForURL(/\/responses\/[0-9a-f-]{36}/);
  await field(page, 'Transfusion started').first().waitFor();
  check('The response is saved with two transfusion rows', await field(page, 'Transfusion started').count() === 2);
  const procedures = await field(page, 'Procedure').evaluateAll(els => els.map(e => e.value));
  check('The transfusion procedure (116859006) was added with it', procedures.includes('116859006'));
  check('The entered PCR number is shown to the Data Entry user', await page.locator('fieldset.phi input').first().inputValue() === PCR);
  await page.goto(`${WEB}/responses`);
  check('The new response appears in the registry', (await page.locator('main').innerText()).includes(PCR));
  await page.screenshot({ path: `${OUT}/3-registry-data-entry.png`, fullPage: true });

  // 2b. Link PCRs: find another agency's PCR by its number, link it, see the master record, unlink it again.
  page.on('dialog', d => d.accept());
  await page.goto(`${WEB}/link`);
  await page.locator('tr', { hasText: PCR }).getByRole('link', { name: 'Link…' }).click();
  await page.waitForURL(/\/responses\/[0-9a-f-]{36}\/links/);
  await page.getByRole('heading', { name: 'Find PCRs to link' }).waitFor();
  await page.locator('form.inline-form input').fill('DUMMY-PCR-0040');
  await page.getByRole('button', { name: 'Search' }).click();
  const candidate = page.locator('table.list').last().locator('tbody tr', { hasText: 'DUMMY Bravo Fire Rescue' });
  await candidate.waitFor();
  check('The linking menu finds another agency\'s PCR by its number, without showing identifiers', !/DUMMY-PCR-0040/.test(await candidate.innerText()));
  await candidate.getByRole('button', { name: 'Link' }).click();
  const linkedTable = page.locator('table.list').first();
  await linkedTable.locator('tbody tr', { hasText: 'DUMMY Bravo Fire Rescue' }).waitFor();
  check('The two PCRs are linked to one patient', await linkedTable.locator('tbody tr').count() >= 2);
  check('One PCR is marked as the master record', await linkedTable.getByText('Master record').count() === 1);
  await page.screenshot({ path: `${OUT}/3b-link-pcrs.png`, fullPage: true });
  await linkedTable.locator('tbody tr', { hasText: 'This PCR' }).getByRole('button', { name: 'Unlink' }).click();
  await page.locator('table.list').first().locator('tbody tr', { hasText: 'DUMMY Bravo Fire Rescue' }).waitFor({ state: 'detached' });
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

// 3. Read Only: no identifier is visible anywhere.
{
  const { context, page } = await signIn('dummy-all-read');
  await page.goto(`${WEB}/responses`);
  const list = await page.content();
  check('Read Only sees the registry', (await page.locator('table.list tbody tr').count()) > 10);
  check('Read Only sees no PCR or incident number in the registry', !/DUMMY-(PCR|INC)/.test(list) && !list.includes('PCR number'));
  await page.locator('table.list tbody tr a').first().click();
  await page.waitForURL(/\/responses\/[0-9a-f-]{36}/);
  await field(page, 'EMS agency').waitFor();
  const one = await page.content();
  check('Read Only opens a response without the identifier block', !one.includes('Identifiers (PHI)') && !/DUMMY-(PCR|INC|RSP)/.test(one));
  check('Read Only cannot edit, save or link', (await page.getByRole('button', { name: 'Save', exact: true }).count()) === 0 && await field(page, 'EMS agency').isDisabled() && (await page.getByRole('link', { name: 'Link PCRs' }).count()) === 0);
  await page.goto(`${WEB}/followups`);
  check('Read Only sees no MRN in hospital follow-up', !/DUMMY-MRN/.test(await page.content()));
  await page.screenshot({ path: `${OUT}/4-read-only.png`, fullPage: true });

  // 4. Dashboard and report, for the same Read Only user.
  await page.goto(`${WEB}/reports`);
  const [dash] = await Promise.all([context.waitForEvent('page'), page.getByRole('button', { name: 'Open the dashboard' }).click()]);
  dash.on('pageerror', e => errors.push(`dashboard: ${e.message}`));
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
  check('The dashboard shows the patient count and KPIs for the dummy data', patients > 20 && /min/.test(await dash.locator('#kpi_median_time').innerText())
    && /%/.test(await dash.locator('#kpi_hcc_rate').innerText()));
  await dash.setViewportSize({ width: 1500, height: 1500 });
  await dash.waitForTimeout(1500);
  await dash.screenshot({ path: `${OUT}/5-dashboard-summary.png` });
  await dash.setViewportSize({ width: 1500, height: 950 });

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

  await tab('Geospatial Heat Map');
  full = await open('Prehospital Transfusion Geospatial Performance Map');
  await full.locator('.js-plotly-plot .mapboxgl-canvas').waitFor({ timeout: 45000 });
  check('The heat map is drawn from scene ZIP codes', await full.locator('.js-plotly-plot .mapboxgl-canvas').count() === 1);
  await dash.waitForTimeout(5000);
  await dash.screenshot({ path: `${OUT}/5d-dashboard-map.png` });
  await close();

  await tab('Case Registry');
  full = await open('SEMSTAR Prehospital Patient Registry');
  await full.locator('table.dataTable tbody tr').first().waitFor({ timeout: 30000 });
  check('The case registry lists patients with sorting and paging', await full.locator('table.dataTable tbody tr').count() === 10 && /Showing 1 to 10/.test(await full.innerText()));
  check('The dashboard shows no identifiers', !/DUMMY-(PCR|INC|MRN)/.test(await dash.content()));
  const [csv] = await Promise.all([dash.waitForEvent('download', { timeout: 60000 }), full.locator('#download_registry').click()]);
  await csv.saveAs(`${OUT}/registry.csv`);
  const csvText = fs.readFileSync(`${OUT}/registry.csv`, 'utf8');
  check('The filtered registry downloads as CSV, with scene ZIP codes and without identifiers',
    csvText.split('\n').length > patients && /"SceneZIP"/.test(csvText) && /"30161"|"31201"|"31204"/.test(csvText) && !/DUMMY-(PCR|INC|MRN)/.test(csvText));
  await dash.screenshot({ path: `${OUT}/5e-dashboard-registry.png` });
  await close();

  await tab('Hospital Outcomes');
  full = await open('Survival After Hospital Arrival');
  await full.locator('.js-plotly-plot .barlayer .point').first().waitFor({ timeout: 30000 });
  check('Hospital outcomes are charted from the follow-up records', await full.locator('.js-plotly-plot .barlayer .point').count() === 5);
  await close();

  // Filters: one agency only.
  await dash.locator('#filter_agency').selectOption({ label: 'DUMMY Alpha County EMS' });
  await dash.waitForFunction(n => Number(document.querySelector('#kpi_total_patients')?.textContent) < n, patients, { timeout: 30000 });
  check('The agency filter narrows every figure', Number(await dash.locator('#kpi_total_patients').innerText()) < patients);

  await tab('SEMSTAR Core Metrics');
  await dash.getByText('Patients transfused before hospital arrival').waitFor({ timeout: 30000 });
  const [download] = await Promise.all([dash.waitForEvent('download', { timeout: 120000 }), dash.locator('#report').click()]);
  await download.saveAs(`${OUT}/semstar-core-report.html`);
  const report = fs.readFileSync(`${OUT}/semstar-core-report.html`, 'utf8');
  check('The R Markdown report downloads from the dashboard', report.includes('SEMSTAR core metrics report') && report.includes('Patients transfused before hospital arrival'));
  await context.close();
}

// 5. Sign-out really signs out.
{
  const { context, page } = await signIn('dummy-hosp-entry');
  await page.goto(`${WEB}/followups`);
  check('Hospital Data Entry sees follow-up records with MRN', /DUMMY-MRN/.test(await page.content()));
  await page.getByRole('link', { name: 'Sign out' }).click();
  await page.waitForURL(`${WEB}/login`);
  await page.goto(`${WEB}/responses`);
  check('After sign-out the application asks to sign in again', page.url().endsWith('/login'));
  await context.close();
}

check('No JavaScript errors in the browser', errors.length === 0);
if (errors.length) console.log(errors.join('\n'));
await browser.close();
console.log(failed ? `${failed} check(s) failed` : 'all browser checks passed');
process.exit(failed ? 1 : 0);
