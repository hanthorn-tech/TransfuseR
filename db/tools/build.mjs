#!/usr/bin/env node
// TransfuseR model build tool. No dependencies.
//
//   node db/tools/build.mjs reference   Read the NEMSIS XSD files and defined lists in references/
//                                       and write model/nemsis_elements.csv and model/nemsis_choices.csv.
//   node db/tools/build.mjs schema      Read model/*.csv and write the generated SQL, the web model,
//                                       the data dictionary and the demo-data purge order.
//
// model/*.csv is the single source of truth. Do not edit generated files by hand.

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { buildImportGuide } from './import-guide.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const p = (...parts) => path.join(ROOT, ...parts);

// ---------------------------------------------------------------- CSV helpers
function parseCsv(text) {
  const rows = [];
  let row = [], cell = '', quoted = false;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (quoted) {
      if (ch === '"' && text[i + 1] === '"') { cell += '"'; i++; }
      else if (ch === '"') quoted = false;
      else cell += ch;
    } else if (ch === '"') quoted = true;
    else if (ch === ',') { row.push(cell); cell = ''; }
    else if (ch === '\n') { row.push(cell); rows.push(row); row = []; cell = ''; }
    else if (ch !== '\r') cell += ch;
  }
  if (cell !== '' || row.length) { row.push(cell); rows.push(row); }
  const header = rows.shift();
  return rows.filter(r => r.some(c => c !== '')).map(r => Object.fromEntries(header.map((h, i) => [h, r[i] ?? ''])));
}
const readCsv = file => parseCsv(fs.readFileSync(p(file), 'utf8'));
const csvCell = v => /[",\n]/.test(String(v)) ? '"' + String(v).replace(/"/g, '""') + '"' : String(v);
function writeCsv(file, header, rows) {
  const out = [header.join(',')].concat(rows.map(r => header.map(h => csvCell(r[h] ?? '')).join(',')));
  fs.writeFileSync(p(file), out.join('\n') + '\n');
}
function write(file, text) {
  fs.mkdirSync(path.dirname(p(file)), { recursive: true });
  fs.writeFileSync(p(file), text);
  console.log('wrote', file);
}
const sqlStr = v => "'" + String(v).replace(/'/g, "''") + "'";
const NEMSIS_ELEMENT = /^[ed][A-Z][A-Za-z]+\.\d+$/;
const unxml = s => s.replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/\s+/g, ' ').trim();

// ------------------------------------------------------------ reference build
function buildReference() {
  const xsdDir = p('references', 'NEMSIS', 'XSD');
  const listDir = p('references', 'NEMSIS', 'defined-lists');
  if (!fs.existsSync(xsdDir)) throw new Error('references/NEMSIS/XSD not found. The reference build needs the source documents.');
  const xsd = Object.fromEntries(fs.readdirSync(xsdDir).filter(f => f.endsWith('.xsd')).map(f => [f, fs.readFileSync(path.join(xsdDir, f), 'utf8')]));
  const allXsd = Object.values(xsd).join('\n');
  const columns = readCsv('model/columns.csv');

  const elementChunk = el => {
    const file = xsd[el.split('.')[0] + '_v3.xsd'];
    if (!file) return null;
    const start = file.indexOf(`<xs:element name="${el}"`);
    if (start < 0) return null;
    const next = file.indexOf('<xs:element name="', start + 10);
    return file.slice(start, next < 0 ? undefined : next);
  };
  const simpleType = name => {
    const start = allXsd.indexOf(`<xs:simpleType name="${name}">`);
    if (start < 0) return null;
    return allXsd.slice(start, allXsd.indexOf('</xs:simpleType>', start));
  };
  const enumerations = (typeName, seen = new Set()) => {
    if (!typeName || seen.has(typeName)) return [];
    seen.add(typeName);
    const body = simpleType(typeName.replace(/^.*:/, ''));
    if (!body) return [];
    const found = [...body.matchAll(/<xs:enumeration value="([^"]+)">\s*<xs:annotation>\s*<xs:documentation>([\s\S]*?)<\/xs:documentation>/g)]
      .map(m => ({ code: m[1], label: unxml(m[2]) }));
    if (found.length) return found;
    const members = body.match(/memberTypes="([^"]+)"/);
    if (members) return members[1].split(/\s+/).flatMap(t => enumerations(t, seen));
    const base = body.match(/base="([^"]+)"/);
    return base && !base[1].startsWith('xs:') ? enumerations(base[1], seen) : [];
  };

  // Element names and usage.
  const elements = [];
  for (const el of [...new Set(columns.map(c => c.element).filter(e => NEMSIS_ELEMENT.test(e)))].sort()) {
    const chunk = elementChunk(el);
    if (!chunk) { console.warn('element not found in XSD:', el); continue; }
    elements.push({
      element: el,
      name: unxml((chunk.match(/<name>([\s\S]*?)<\/name>/) || [, ''])[1]),
      usage: unxml((chunk.match(/<usage>([\s\S]*?)<\/usage>/) || [, ''])[1]),
    });
  }
  writeCsv('model/nemsis_elements.csv', ['element', 'name', 'usage'], elements);
  console.log('wrote model/nemsis_elements.csv', elements.length);

  // Choice sets.
  const choices = [];
  for (const set of [...new Set(columns.map(c => c.choice_set).filter(Boolean))].sort()) {
    if (NEMSIS_ELEMENT.test(set)) {
      const chunk = elementChunk(set);
      if (!chunk) { console.warn('choice element not found:', set); continue; }
      const tag = chunk.slice(0, chunk.indexOf('>'));
      const type = (tag.match(/type="([^"]+)"/) || chunk.match(/base="([^"]+)"/) || [])[1];
      const values = enumerations(type).filter(v => !/^(77010|88010)/.test(v.code)); // not NOT values or pertinent negatives
      if (!values.length) console.warn('no enumerations for', set, type);
      values.forEach((v, i) => choices.push({
        set_code: set, code: v.code, label: v.label.replace(/\s*\(DEPRECATED\)/i, ''), source_label: '', category: '',
        sort_order: i + 1, active: /DEPRECATED/i.test(v.label) ? 0 : 1,
      }));
    } else if (set.startsWith('list.')) {
      const file = path.join(listDir, set.slice(5) + '.xml');
      if (!fs.existsSync(file)) { console.warn('defined list not found:', set); continue; }
      const xml = fs.readFileSync(file, 'utf8');
      const field = (code, name) => unxml((code.match(new RegExp(`<${name}(?:\\s[^>]*)?>([\\s\\S]*?)</${name}>`)) || [, ''])[1]);
      [...xml.matchAll(/<Code[\s>][\s\S]*?<\/Code>/g)].forEach((m, i) => {
        const source = field(m[0], 'SourceLabel'), suggested = field(m[0], 'SuggestedLabel');
        choices.push({ set_code: set, code: field(m[0], 'Value'), label: suggested || source, source_label: source,
          category: field(m[0], 'Category'), sort_order: i + 1, active: 1 });
      });
    }
  }
  writeCsv('model/nemsis_choices.csv', ['set_code', 'code', 'label', 'source_label', 'category', 'sort_order', 'active'], choices);
  console.log('wrote model/nemsis_choices.csv', choices.length);
  // SEMSTAR core and expanded metrics with their validated data element mappings.
  const metrics = [];
  const clean = t => t.replace(/~~[^~]*~~\s*→?\s*/g, '').replace(/\*\(truncated\)\*/g, '').replace(/[*`]/g, '').replace(/\s+/g, ' ').trim();
  for (const [set, file] of [['Core', 'core-metrics-data-elements.md'], ['Expanded', 'expanded-metrics-data-elements.md']]) {
    const md = p('references', 'SEMSTAR', file);
    if (!fs.existsSync(md)) { console.warn('SEMSTAR table not found:', file); continue; }
    for (const line of fs.readFileSync(md, 'utf8').split('\n')) {
      const cells = line.split('|').map(c => c.trim());
      if (!/^\d+$/.test(cells[1] || '')) continue;
      metrics.push({ set, number: cells[1], metric: clean(cells[2]), source: clean(cells[3]), data_element: clean(cells[5]) === '—' ? '' : clean(cells[5]), status: clean(cells[6]) });
    }
  }
  if (metrics.length) {
    writeCsv('model/semstar_metrics.csv', ['set', 'number', 'metric', 'source', 'data_element', 'status'], metrics);
    console.log('wrote model/semstar_metrics.csv', metrics.length);
  }
}

// --------------------------------------------------------------- schema build
const SQL_TYPE = { text: 'text', int: 'integer', numeric: 'numeric', bool: 'boolean', date: 'date', timestamptz: 'timestamptz',
  uuid: 'uuid', choice: 'text', choices: 'text[]', ynu: 'text', jsonb: 'jsonb' };
const humanize = s => s.replace(/_id$/, '').replace(/_at$/, ' date and time').replace(/_/g, ' ').replace(/^./, c => c.toUpperCase());

function loadModel() {
  const tables = readCsv('model/tables.csv');
  const columns = readCsv('model/columns.csv');
  const elements = Object.fromEntries((fs.existsSync(p('model/nemsis_elements.csv')) ? readCsv('model/nemsis_elements.csv') : []).map(e => [e.element, e]));
  const choices = readCsv('model/local_choices.csv').map(c => ({ source_label: '', category: '', ...c }))
    .concat(fs.existsSync(p('model/nemsis_choices.csv')) ? readCsv('model/nemsis_choices.csv') : []);
  const sets = new Set(choices.map(c => c.set_code));
  const byName = Object.fromEntries(tables.map(t => [t.table, t]));
  const errors = [];
  for (const t of tables) {
    t.columns = columns.filter(c => c.table === t.table);
    if (!t.columns.length) errors.push(`table ${t.table} has no columns`);
    if (t.parent && !t.columns.some(c => c.column === t.parent)) errors.push(`${t.table}: parent column ${t.parent} not found`);
  }
  for (const c of columns) {
    if (!byName[c.table]) errors.push(`column ${c.table}.${c.column}: unknown table`);
    if (!SQL_TYPE[c.type]) errors.push(`column ${c.table}.${c.column}: unknown type ${c.type}`);
    if (c.ref && !byName[c.ref]) errors.push(`column ${c.table}.${c.column}: unknown ref ${c.ref}`);
    if (c.type === 'ynu') c.choice_set = 'local.yes_no_unknown';
    if ((c.type === 'choice' || c.type === 'choices') && !c.choice_set) errors.push(`column ${c.table}.${c.column}: choice without a set`);
    if (c.choice_set && !sets.has(c.choice_set)) errors.push(`column ${c.table}.${c.column}: choice set ${c.choice_set} has no values`);
    c.basedOn = c.element.startsWith('~');
    if (c.basedOn) c.element = c.element.slice(1);
    const el = c.basedOn ? null : elements[c.element];
    c.label = c.label || (el && el.name) || humanize(c.column);
    c.usage = (el && el.usage) || '';
  }
  if (errors.length) { console.error(errors.join('\n')); process.exit(1); }
  return { tables, columns, choices, byName };
}

function buildSchema() {
  const { tables, choices, byName } = loadModel();
  const q = t => `${t.schema}.${t.table}`;

  // ---- 010_schema.sql
  let sql = '-- GENERATED by db/tools/build.mjs from model/*.csv. Do not edit by hand.\n\n';
  const later = [];
  for (const t of tables) {
    const std = t.std === '1';
    const lines = ['  id uuid primary key default gen_random_uuid()'];
    for (const c of t.columns) {
      let line = `  ${c.column} ${SQL_TYPE[c.type]}`;
      if (c.required === '1') line += ' not null';
      if (c.default !== '') line += ' default ' + (/^(true|false|now\(\)|-?\d+(\.\d+)?)$/.test(c.default) ? c.default : sqlStr(c.default));
      lines.push(line);
      if (c.ref) {
        const action = c.required === '1' ? 'cascade' : 'set null';
        later.push(`alter table ${q(t)} add constraint ${t.table}_${c.column}_fkey foreign key (${c.column}) references ${q(byName[c.ref])}(id) on delete ${action};`);
        later.push(`create index ${t.table}_${c.column}_idx on ${q(t)} (${c.column});`);
      }
    }
    if (std) lines.push('  is_demo boolean not null default false', '  created_at timestamptz not null default now()', '  created_by uuid',
      '  updated_at timestamptz not null default now()', '  updated_by uuid');
    sql += `create table ${q(t)} (\n${lines.join(',\n')}\n);\ncomment on table ${q(t)} is ${sqlStr(t.label)};\n`;
    for (const u of t.unique.split(';').filter(Boolean)) {
      later.push(`alter table ${q(t)} add constraint ${t.table}_${u.replace(/\+/g, '_')}_key unique (${u.replace(/\+/g, ', ')});`);
    }
    if (std) later.push(`create trigger stamp before insert or update on ${q(t)} for each row execute function transfuser.stamp();`);
    // A record made by a demo account is a demo record, whatever the form sent. Runs first (triggers fire in name order).
    if (std) later.push(`create trigger aa_set_demo before insert on ${q(t)} for each row execute function transfuser.set_demo();`);
    if (std && t.parent) {
      const parent = byName[t.columns.find(c => c.column === t.parent).ref];
      later.push(`create trigger inherit_demo before insert on ${q(t)} for each row execute function transfuser.inherit_demo(${sqlStr(q(parent))}, ${sqlStr(t.parent)});`);
    }
    const choiceCols = t.columns.filter(c => c.choice_set && t.table !== 'choice_option');
    if (choiceCols.length) {
      later.push(`create trigger check_choices before insert or update on ${q(t)} for each row execute function transfuser.check_choices(${choiceCols.map(c => `${sqlStr(c.column)}, ${sqlStr(c.choice_set)}`).join(', ')});`);
    }
    sql += '\n';
  }
  write('db/migrations/010_schema.sql', sql + later.join('\n') + '\n');

  // ---- 030_policies.sql
  const fn = { agency: 'agency_id', facility: 'facility_id', response: 'transfuser.response_agency(response_id)',
    encounter: 'transfuser.encounter_facility(encounter_id)', monthly: 'transfuser.monthly_agency(monthly_id)' };
  let pol = '-- GENERATED by db/tools/build.mjs from model/tables.csv. Do not edit by hand.\n-- Row-level security. The scope column of model/tables.csv decides the policies of each table.\n\n';
  for (const t of tables) {
    const name = q(t);
    pol += `alter table ${name} enable row level security;\n`;
    const policy = (cmd, roles, using, check) => {
      pol += `create policy ${t.table}_${cmd} on ${name} for ${cmd} to ${roles}` + (using ? ` using (${using})` : '') + (check ? ` with check (${check})` : '') + ';\n';
    };
    const readWrite = (read, write, insert = write, del = write) => {
      policy('select', 'transfuser_app, transfuser_report', read);
      policy('insert', 'transfuser_app', null, insert);
      policy('update', 'transfuser_app', write, write);
      policy('delete', 'transfuser_app', del);
      pol += `grant select on ${name} to transfuser_app, transfuser_report;\ngrant insert, update, delete on ${name} to transfuser_app;\n`;
    };
    const A = 'transfuser.is_admin()';
    switch (t.scope) {
      case 'public_read':
        policy('select', 'transfuser_app, transfuser_report', 'true');
        pol += `grant select on ${name} to transfuser_app, transfuser_report;\n`; break;
      case 'agency_self': readWrite('transfuser.can_read_agency(id)', 'transfuser.can_edit_agency(id)', A, A); break;
      case 'facility_self': readWrite('transfuser.has_any_grant()', 'transfuser.can_edit_facility(id)', A, A); break;
      case 'facility_child': readWrite('transfuser.has_any_grant()', A); break;
      // Suppliers: a shared directory. An Agency Admin can request one; only an Admin approves, edits or removes.
      case 'supplier':
        readWrite(`transfuser.has_any_grant() and (status = 'approved' or ${A} or transfuser.can_read_agency(requested_by_agency_id))`, A,
          `${A} or (status = 'requested' and transfuser.can_edit_agency(requested_by_agency_id))`, A); break;
      // Agency and Hospital Admins see the users who hold a grant on their agency or hospital. Only an Admin changes users and grants.
      case 'user_self': readWrite(`id = transfuser.current_user_id() or ${A} or transfuser.can_manage_user(id)`, A); break;
      case 'grant_self': readWrite(`user_id = transfuser.current_user_id() or ${A} or transfuser.can_edit_agency(agency_id) or transfuser.can_edit_facility(facility_id)`, A); break;
      case 'admin': readWrite(A, A); break;
      case 'agency': case 'monthly':
        readWrite(`transfuser.can_read_agency(${fn[t.scope]})`, `transfuser.can_write_agency(${fn[t.scope]})`); break;
      // An EMS response is readable through its own agency, or through a linked PCR of the same patient.
      case 'response_root':
        readWrite('transfuser.can_read_agency(agency_id) or transfuser.can_read_case(case_id)', 'transfuser.can_write_agency(agency_id)'); break;
      case 'response':
        readWrite('transfuser.can_read_response(response_id)', `transfuser.can_write_agency(${fn.response})`); break;
      // Patient cases are changed only by the linking functions.
      case 'case_self':
        policy('select', 'transfuser_app, transfuser_report', 'transfuser.can_read_case(id)');
        pol += `grant select on ${name} to transfuser_app, transfuser_report;\n`; break;
      case 'facility': case 'encounter':
        readWrite(`transfuser.can_read_facility(${fn[t.scope]})`, `transfuser.can_write_facility(${fn[t.scope]})`); break;
      case 'none': pol += `-- ${name}: no direct access. Reached only through security definer functions.\n`; break;
      default: throw new Error(`unknown scope ${t.scope} on ${t.table}`);
    }
    // Demo and real records never mix. Demo accounts see only demo records. Real accounts never see demo records,
    // except that an Admin sees the demo accounts themselves so they can be managed.
    if (!['none', 'public_read'].includes(t.scope) && (t.std === '1' || t.columns.some(c => c.column === 'is_demo'))) {
      const same = ['user_self', 'grant_self'].includes(t.scope)
        ? '(not (select transfuser.is_demo_user()) or is_demo)' : 'is_demo = (select transfuser.is_demo_user())';
      pol += `create policy ${t.table}_demo_split on ${name} as restrictive for all to transfuser_app, transfuser_report using (${same}) with check (${same});\n`;
    }
    pol += '\n';
  }
  write('db/migrations/030_policies.sql', pol);

  // ---- 040_reference_data.sql
  let ref = '-- GENERATED by db/tools/build.mjs from model/local_choices.csv and model/nemsis_choices.csv. Do not edit by hand.\n\n';
  ref += 'create temporary table choice_load (like transfuser.choice_option including defaults) on commit drop;\n';
  for (let i = 0; i < choices.length; i += 200) {
    ref += 'insert into choice_load (set_code, code, label, source_label, category, sort_order, active) values\n' +
      choices.slice(i, i + 200).map(c => `  (${sqlStr(c.set_code)}, ${sqlStr(c.code)}, ${sqlStr(c.label)}, ${c.source_label ? sqlStr(c.source_label) : 'null'}, ${c.category ? sqlStr(c.category) : 'null'}, ${Number(c.sort_order) || 0}, ${c.active === '0' || c.active === 0 ? 'false' : 'true'})`).join(',\n') + ';\n';
  }
  ref += `insert into transfuser.choice_option (set_code, code, label, source_label, category, sort_order, active)
  select set_code, code, label, source_label, category, sort_order, active from choice_load
  on conflict (set_code, code) do update set label = excluded.label, source_label = excluded.source_label,
    category = excluded.category, sort_order = excluded.sort_order, active = excluded.active;
delete from transfuser.choice_option o where not exists (select 1 from choice_load l where l.set_code = o.set_code and l.code = o.code)
  and coalesce(o.category, '') not in ('unlisted', 'added');   -- codes an import found, and codes an Admin put on a list
`;
  write('db/migrations/040_reference_data.sql', ref);

  // ---- web model
  const webModel = { generated: 'db/tools/build.mjs', tables: {} };
  for (const t of tables) {
    webModel.tables[t.table] = { schema: t.schema, label: t.label, group: t.group, scope: t.scope, parent: t.parent || null,
      columns: t.columns.map(c => ({ name: c.column, type: c.type, required: c.required === '1', ref: c.ref || null,
        choiceSet: c.choice_set || null, element: c.element ? (c.basedOn ? `based on ${c.element}` : c.element) : null, source: c.source || null, section: c.section || null,
        label: c.label, ui: c.ui === '1', temp: c.temp === '1', notes: c.notes || null })) };
  }
  write('web/src/generated/model.json', JSON.stringify(webModel, null, 1) + '\n');

  // ---- data dictionary
  let dd = '# TransfuseR data dictionary\n\nGenerated by `db/tools/build.mjs` from `model/*.csv`. Do not edit by hand.\n\n' +
    'Every table also has `id` (random GUID). Data tables also have `is_demo`, `created_at`, `created_by`, `updated_at` and `updated_by`.\n' +
    'Columns marked *temporary* are local fields that are expected to change when NEMSIS adds blood product elements.\n';
  for (const group of [...new Set(tables.map(t => t.group))]) {
    dd += `\n## ${group}\n`;
    for (const t of tables.filter(x => x.group === group)) {
      dd += `\n### ${t.label} (\`${q(t)}\`)\n\n| Column | Type | Required | Element | Source | Choice set | Label | Notes |\n|---|---|---|---|---|---|---|---|\n`;
      for (const c of t.columns) {
        dd += `| \`${c.column}\` | ${c.type}${c.ref ? ' → ' + c.ref : ''} | ${c.required === '1' ? 'yes' : ''} | ${c.basedOn ? 'based on ' : ''}${c.element} | ${c.source} | ${c.choice_set ? '`' + c.choice_set + '`' : ''} | ${c.label} | ${c.temp === '1' ? '*temporary.* ' : ''}${c.notes} |\n`;
      }
    }
  }
  write('docs/data-dictionary.md', dd);

  // ---- NEMSIS and registry element mapping
  const mapped = tables.flatMap(t => t.columns.filter(c => c.element && !c.basedOn).map(c => ({ ...c, where: `${q(t)}.${c.column}` })));
  let map = '# Element mapping\n\nGenerated by `db/tools/build.mjs` from `model/columns.csv`. Do not edit by hand.\n\n' +
    'Each row links a source element to the column that stores it. SEMSTAR metric numbers are in the notes of `docs/data-dictionary.md`.\n';
  for (const [title, test] of [['NEMSIS 3.5.1 elements', c => NEMSIS_ELEMENT.test(c.element)], ['Registry elements (NTDS, ITDX)', c => !NEMSIS_ELEMENT.test(c.element)]]) {
    map += `\n## ${title}\n\n| Element | Name | NEMSIS usage | Stored in | Notes |\n|---|---|---|---|---|\n`;
    for (const c of mapped.filter(test).sort((a, b) => a.element.localeCompare(b.element, 'en', { numeric: true }) || a.where.localeCompare(b.where))) {
      map += `| ${c.element} | ${c.label} | ${c.usage} | \`${c.where}\` | ${c.notes} |\n`;
    }
  }
  const manual = tables.flatMap(t => t.columns.filter(c => (!c.element || c.basedOn) && ['SEMSTAR', 'NASEMSO', 'AABB', 'ISBT 128', 'FDA'].includes(c.source) || c.basedOn).map(c => ({ ...c, notes: (c.basedOn ? `Based on ${c.element}, not the element itself. ` : '') + c.notes })).map(c => ({ ...c, where: `${q(t)}.${c.column}` })));
  map += '\n## Manual entry and local fields (no standard element yet)\n\n| Source | Label | Stored in | Notes |\n|---|---|---|---|\n' +
    manual.map(c => `| ${c.source} | ${c.label} | \`${c.where}\` | ${c.temp === '1' ? '*temporary.* ' : ''}${c.notes} |`).join('\n') + '\n';
  write('docs/element-mapping.md', map);

  // ---- SEMSTAR metric mapping: every core and expanded metric, its data elements, and where TransfuseR stores it
  if (fs.existsSync(p('model/semstar_metrics.csv'))) {
    const all = tables.flatMap(t => t.columns.map(c => ({ ...c, where: `${t.table}.${c.column}` })));
    const byMetric = {};                                   // "Core 12" -> columns whose notes name that metric
    for (const c of all) {
      for (const seg of c.notes.match(/SEMSTAR[^.]*/g) || []) {
        let set = 'Core';
        for (const m of seg.matchAll(/(core|expanded)|(\d+)(?:-(\d+))?/gi)) {
          if (m[1]) { set = m[1][0].toUpperCase() + m[1].slice(1).toLowerCase(); continue; }
          for (let n = Number(m[2]); n <= Number(m[3] || m[2]); n++) (byMetric[`${set} ${n}`] ||= []).push(c.where);
        }
      }
    }
    const rows = readCsv('model/semstar_metrics.csv').map(m => {
      const found = new Set(byMetric[`${m.set} ${m.number}`] || []);
      if (!found.size) {
        for (const id of m.data_element.match(/\b[ed][A-Z][A-Za-z]+\.(?:\d+|\*)/g) || []) {
          for (const c of all) if (!c.basedOn && (id.endsWith('*') ? c.element.startsWith(id.slice(0, -1)) : c.element === id)) found.add(c.where);
        }
        for (const c of all) if (c.element && !c.basedOn && !NEMSIS_ELEMENT.test(c.element) && m.data_element.includes(c.element)) found.add(c.where);
      }
      const list = [...found];
      return { Set: m.set, Number: m.number, Metric: m.metric, Source: m.source, 'Data element': m.data_element || 'Manual entry',
        'Stored in TransfuseR': list.length ? list.slice(0, 6).join(', ') + (list.length > 6 ? ', …' : '') : 'Not collected' };
    });
    writeCsv('r/data/semstar_mapping.csv', ['Set', 'Number', 'Metric', 'Source', 'Data element', 'Stored in TransfuseR'], rows);
    let doc = '# SEMSTAR metric mapping\n\nGenerated by `db/tools/build.mjs`. Do not edit by hand.\n\nEvery SEMSTAR core and expanded metric, its validated data elements, and the column that stores it. ' +
      '"Not collected" marks a metric this build has no field for.\n';
    for (const set of ['Core', 'Expanded']) {
      doc += `\n## ${set} metrics\n\n| # | Metric | Source | Data element | Stored in |\n|---|---|---|---|---|\n` +
        rows.filter(r => r.Set === set).map(r => `| ${r.Number} | ${r.Metric} | ${r.Source} | ${r['Data element']} | ${r['Stored in TransfuseR'] === 'Not collected' ? '*Not collected*' : '`' + r['Stored in TransfuseR'].replace(/, /g, '`, `') + '`'} |`).join('\n') + '\n';
    }
    write('docs/semstar-mapping.md', doc);
    console.log(`SEMSTAR mapping: ${rows.length} metrics, ${rows.filter(r => r['Stored in TransfuseR'] === 'Not collected').length} not collected`);
  }

  // ---- the guide to the 11 import files
  buildImportGuide({ readCsv, write, choices });

  // ---- purge order: children before parents
  const depth = t => { let d = 0, cur = t; while (cur.parent) { cur = byName[cur.columns.find(c => c.column === cur.parent).ref]; d++; } return d; };
  const demoTables = tables.filter(t => t.std === '1' || t.columns.some(c => c.column === 'is_demo'));
  const order = demoTables.map(t => ({ name: q(t), d: t.std === '1' ? depth(t) : 99 })).sort((a, b) => b.d - a.d);
  // hospital_encounter also depends on ems_response; ems_response and facility come after it because of depth, agency and app_user last.
  write('db/demo/purge_order.txt', order.map(o => o.name).join('\n') + '\n');
  console.log(`model ok: ${tables.length} tables, ${tables.reduce((n, t) => n + t.columns.length, 0)} columns, ${choices.length} choice values`);
}

const cmd = process.argv[2];
if (cmd === 'reference') buildReference();
else if (cmd === 'schema') buildSchema();
else { console.error('usage: build.mjs reference|schema'); process.exit(1); }
