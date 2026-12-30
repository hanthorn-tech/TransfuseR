#!/usr/bin/env node
// Acceptance test for the demo without a password. Needs a demo that runs with DEMO_NO_PASSWORD=1, and resets its data:
//   node tests/open-demo.mjs
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const env = Object.fromEntries(fs.readFileSync(path.join(root, '.env'), 'utf8').split('\n')
  .filter(l => l && !l.startsWith('#') && l.includes('=')).map(l => [l.slice(0, l.indexOf('=')), l.slice(l.indexOf('=') + 1)]));
const WEB = process.env.PUBLIC_WEB_URL || env.PUBLIC_WEB_URL || `http://${env.PUBLIC_HOST}:${env.WEB_PORT}`;
let passed = 0, failed = 0;
const check = (name, ok, detail = '') => { if (ok) passed++; else { failed++; console.log(`FAIL  ${name} ${detail}`); } };

const cookiesOf = res => res.headers.getSetCookie().map(c => c.split(';')[0]);
async function signIn(provider, fields) {
  const c = await fetch(`${WEB}/api/auth/csrf`);
  const { csrfToken } = await c.json();
  const res = await fetch(`${WEB}/api/auth/callback/${provider}`, { method: 'POST', redirect: 'manual',
    headers: { 'content-type': 'application/x-www-form-urlencoded', cookie: cookiesOf(c).join('; ') }, body: new URLSearchParams({ csrfToken, json: 'true', ...fields }) });
  return cookiesOf(res).find(x => /session-token=./.test(x)) ?? null;
}
const open = username => signIn('demo', { username });
const call = async (cookie, method, url, body) => {
  const res = await fetch(WEB + url, { method, redirect: 'manual', headers: { 'content-type': 'application/json', cookie }, body: body ? JSON.stringify(body) : undefined });
  const text = await res.text(); let json = null; try { json = JSON.parse(text); } catch { /* not json */ }
  return { status: res.status, json, text };
};
const signOut = cookie => call(cookie, 'GET', '/api/logout');

const login = await (await fetch(`${WEB}/login`)).text();
check('the sign-in page lists the user types', /id="demo-user"/.test(login) && login.includes('value="demo-all-read"') && login.includes('value="demo-ems-entry"'));
check('the list has no Admin and no account without a role', !login.includes('demo-admin') && !login.includes('demo-nogrant'));
check('the demo Admin does not open without a password', !(await open('demo-admin')));
check('a real account does not open without a password', !(await open('admin')) && !(await open('')) && !(await open('no-such-user')));

const viewer = await open('demo-all-read'), entry = await open('demo-ems-entry');
const admin = await signIn('local', { username: 'demo-admin', password: env.DEMO_ADMIN_PASSWORD });
check('two visitors sign in without a password, and the Admin with one', !!viewer && !!entry && !!admin);

const list = async () => (await call(viewer, 'GET', '/api/responses')).json;
const before = await list();
const own = (await call(entry, 'GET', '/api/responses')).json.filter(r => r.own);   // not the linked PCRs of other agencies
const gone = own[0].id;
const original = (await call(entry, 'GET', `/api/responses/${gone}`)).json;
check('a visitor deletes a record', (await call(entry, 'DELETE', `/api/responses/${gone}`)).status === 200 && !(await list()).some(r => r.id === gone));
const added = { username: `demo-open-${Date.now()}`, first_name: 'DEMO', last_name: 'Open', email: 'demo-open@example.invalid', phone: '000-000-0299' };
check('the Admin adds a user', (await call(admin, 'POST', '/api/admin/users', added)).status === 200);

const t0 = Date.now(), out = await signOut(entry), ms = Date.now() - t0;
check('signing out leads to the sign-in page', out.status === 307 || out.status === 302, String(out.status));
const after = await list();
check('the other visitor is still signed in, and sees the original records', Array.isArray(after) && after.length === before.length && after.some(r => r.id === gone));
const again = await open('demo-ems-entry');
const restored = (await call(again, 'GET', `/api/responses/${gone}`)).json;
check('the deleted record is back exactly as it was', JSON.stringify(restored) === JSON.stringify(original));
const users = (await call(admin, 'GET', '/api/admin/users')).json.users;
check('the added user is gone, and the Admin still signed in', !users.some(u => u.username === added.username) && users.some(u => u.username === 'demo-admin'));
check('the added user can no longer sign in', !(await signIn('local', { username: added.username, password: env.DEMO_PASSWORD })));
check('the Admin password still works after a reset', !!(await signIn('local', { username: 'demo-admin', password: env.DEMO_ADMIN_PASSWORD })));

// Several people signing out while others save.
const crowd = await Promise.all(Array.from({ length: 6 }, () => open('demo-ems-entry')));
const results = await Promise.all(crowd.map((c, i) => (i % 2 ? signOut(c) : call(c, 'DELETE', `/api/responses/${own[i + 1].id}`))));
check('sign-outs and changes at the same time do not fail', results.every((r, i) => (i % 2 ? r.status < 400 : [200, 404].includes(r.status))), results.map(r => r.status).join());
await signOut(again);
check('the demo is back to the original records', (await list()).length === before.length);

console.log(`\n${passed} passed, ${failed} failed (one sign-out with its reset took ${ms} ms)`);
process.exit(failed ? 1 : 0);
