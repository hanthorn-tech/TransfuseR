// Shared settings for the document forms.
import type { ChildDef, IdentifierField } from '@/components/DocForm';
import { choiceSetsOf, formColumns } from './model';
import { agencyScope, facilityScope, type CurrentUser } from './perms';
import type { Refs } from './services';

export const RESPONSE_CHILDREN: ChildDef[] = [
  { key: 'vitals', table: 'vital_sign', title: 'Vital signs', help: 'Enter each set with its time, so it can be placed before or after the transfusion.' },
  { key: 'procedures', table: 'procedure_performed', title: 'Procedures' },
  { key: 'medications', table: 'medication_administered', title: 'Medications (not blood products)' },
  { key: 'transfusions', table: 'transfusion', title: 'Blood products transfused',
    help: 'One row per unit. The procedure "Transfusion of blood product" (116859006) is added for you when a unit is recorded (NASEMSO rule).' },
  { key: 'airway', table: 'airway_management', title: 'Airway management' },
  { key: 'arrest', table: 'cardiac_arrest', title: 'Cardiac arrest', single: true },
];
export const FOLLOWUP_CHILDREN: ChildDef[] = [
  { key: 'labs', table: 'hospital_lab', title: 'Labs' },
  { key: 'procedures', table: 'hospital_procedure', title: 'Hospital interventions' },
  { key: 'reactions', table: 'transfusion_reaction', title: 'Transfusion reactions in the first 24 hours' },
];
export const MONTHLY_CHILDREN: ChildDef[] = [
  { key: 'inventory', table: 'agency_monthly_inventory', title: 'Blood inventory',
    help: 'One row for each blood product, and for each supplier when you track by supplier. Units transfused are not entered here: they are counted from the PCRs.' },
];
/** A new monthly report starts with one row for each blood product. */
export const MONTHLY_START = { inventory: ['whole_blood', 'prbc', 'plasma', 'dried_plasma', 'other'].map(product_category => ({ product_category })) };
export const FACILITY_CHILDREN: ChildDef[] = [
  { key: 'location_codes', table: 'facility_location_code', title: 'State location codes', help: 'The code that identifies this hospital in each state facility list.' },
];

export const setsFor = (root: string, children: ChildDef[] = []) => choiceSetsOf(root, ...children.map(c => c.table));

// Widest first: the incident (every unit and patient of the agency), the response (one unit), the PCR (one patient of that unit).
const IDENTIFIER_ORDER = ['incident_number', 'response_number', 'pcr_number'];
export const RESPONSE_IDENTIFIERS: IdentifierField[] = formColumns('response_identifier')
  .map(c => ({ name: c.name, label: c.label, element: c.element ?? undefined, help: c.notes?.replace(/^PHI\.\s*/, '') || undefined }))
  .sort((a, b) => IDENTIFIER_ORDER.indexOf(a.name) - IDENTIFIER_ORDER.indexOf(b.name));
const pick = (name: string) => RESPONSE_IDENTIFIERS.find(f => f.name === name)!;
export const FOLLOWUP_IDENTIFIERS: IdentifierField[] = [
  { name: 'mrn', label: 'Medical record number (MRN)', help: 'This patient, every encounter at the hospital.' },
  { name: 'csn', label: 'Chart number (CSN)', help: 'This patient, this encounter.' },
  { ...pick('incident_number'), readOnly: true, help: 'From the EMS record of the transporting unit.' },
  { ...pick('pcr_number'), readOnly: true, help: 'The transporting unit\'s PCR: the master record of this patient.' },
];

/** Keep only the agencies or hospitals the user may write to, for the pickers on entry forms. */
export function writableRefs(user: CurrentUser, refs: Refs): Refs {
  const a = agencyScope(user, 'write'), f = facilityScope(user, 'write');
  return {
    agencies: a === 'all' ? refs.agencies : refs.agencies.filter(x => a.includes(x.id)),
    facilities: f === 'all' ? refs.facilities : refs.facilities.filter(x => f.includes(x.id)),
    suppliers: refs.suppliers,
  };
}
