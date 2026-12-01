// Permission rules for the API layer. The database enforces the same rules again with row-level security
// (db/migrations/020_security.sql); keep the two in step.

export type Grant = { id: string; role: string; agency_id: string | null; facility_id: string | null };
export type CurrentUser = {
  id: string;
  username: string;
  displayName: string;
  /** A demo account: everything it sees is fictional. */
  isDemo?: boolean;
  grants: Grant[];
};

export const ROLE_LABELS: Record<string, string> = {
  admin: 'Admin',
  all_data_entry: 'All Data Entry',
  all_ems_data_entry: 'All EMS Data Entry',
  all_hospital_data_entry: 'All Hospital Data Entry',
  all_read_only: 'All Read Only',
  all_ems_read_only: 'All EMS Read Only',
  all_hospital_read_only: 'All Hospital Read Only',
  ems_data_entry: 'EMS Data Entry',
  hospital_data_entry: 'Hospital Data Entry',
  ems_read_only: 'EMS Read Only',
  hospital_read_only: 'Hospital Read Only',
  agency_admin: 'Agency Admin',
  hospital_admin: 'Hospital Admin',
};
export const AGENCY_ROLES = ['ems_data_entry', 'ems_read_only', 'agency_admin'];
export const FACILITY_ROLES = ['hospital_data_entry', 'hospital_read_only', 'hospital_admin'];

const RULES = {
  readAgency: { all: ['admin', 'all_data_entry', 'all_ems_data_entry', 'all_read_only', 'all_ems_read_only'], scoped: AGENCY_ROLES },
  writeAgency: { all: ['admin', 'all_data_entry', 'all_ems_data_entry'], scoped: ['ems_data_entry', 'agency_admin'] },
  editAgency: { all: ['admin'], scoped: ['agency_admin'] },
  readFacility: { all: ['admin', 'all_data_entry', 'all_hospital_data_entry', 'all_read_only', 'all_hospital_read_only'], scoped: FACILITY_ROLES },
  writeFacility: { all: ['admin', 'all_data_entry', 'all_hospital_data_entry'], scoped: ['hospital_data_entry', 'hospital_admin'] },
  editFacility: { all: ['admin'], scoped: ['hospital_admin'] },
} as const;
type Rule = keyof typeof RULES;

function check(user: CurrentUser, rule: Rule, id: string | null | undefined): boolean {
  const { all, scoped } = RULES[rule];
  const key = rule.endsWith('Agency') ? 'agency_id' : 'facility_id';
  return user.grants.some(g => (all as readonly string[]).includes(g.role) || (!!id && (scoped as readonly string[]).includes(g.role) && g[key] === id));
}
/** 'all', or the list of agency or hospital ids the rule covers for this user. */
function scope(user: CurrentUser, rule: Rule): 'all' | string[] {
  const { all, scoped } = RULES[rule];
  if (user.grants.some(g => (all as readonly string[]).includes(g.role))) return 'all';
  const key = rule.endsWith('Agency') ? 'agency_id' : 'facility_id';
  return [...new Set(user.grants.filter(g => (scoped as readonly string[]).includes(g.role)).map(g => g[key]).filter((v): v is string => !!v))];
}
const any = (s: 'all' | string[]) => s === 'all' || s.length > 0;

export const isAdmin = (u: CurrentUser) => u.grants.some(g => g.role === 'admin');
export const canReadAgency = (u: CurrentUser, id?: string | null) => check(u, 'readAgency', id);
/** Write access is also PHI access: only Admin and Data Entry accounts see identifiers. */
export const canWriteAgency = (u: CurrentUser, id?: string | null) => check(u, 'writeAgency', id);
export const canEditAgency = (u: CurrentUser, id?: string | null) => check(u, 'editAgency', id);
export const canReadFacility = (u: CurrentUser, id?: string | null) => check(u, 'readFacility', id);
export const canWriteFacility = (u: CurrentUser, id?: string | null) => check(u, 'writeFacility', id);
export const canEditFacility = (u: CurrentUser, id?: string | null) => check(u, 'editFacility', id);

export const agencyScope = (u: CurrentUser, kind: 'read' | 'write' | 'edit') => scope(u, `${kind}Agency` as Rule);
export const facilityScope = (u: CurrentUser, kind: 'read' | 'write' | 'edit') => scope(u, `${kind}Facility` as Rule);

/** The user portal: an Admin manages every user; Agency and Hospital Admins see the users of their agency or hospital. */
export const canManageUsers = (u: CurrentUser) => isAdmin(u) || any(agencyScope(u, 'edit')) || any(facilityScope(u, 'edit'));

export function capabilities(u: CurrentUser) {
  return {
    admin: isAdmin(u),
    emsRead: any(agencyScope(u, 'read')),
    emsWrite: any(agencyScope(u, 'write')),
    agencyEdit: any(agencyScope(u, 'edit')),
    hospitalRead: any(facilityScope(u, 'read')),
    hospitalWrite: any(facilityScope(u, 'write')),
    facilityEdit: any(facilityScope(u, 'edit')),
    users: canManageUsers(u),
  };
}
export type Capabilities = ReturnType<typeof capabilities>;
