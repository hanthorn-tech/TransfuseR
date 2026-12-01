// Sign-in accounts. TransfuseR signs people in through any OIDC provider. When the bundled Keycloak is that
// provider (IDP_MANAGEMENT=keycloak), the user portal also creates, updates, disables and removes the sign-in
// accounts there, so an administrator works in one place. With any other provider (for example Microsoft Entra ID)
// the accounts and the password rules belong to that provider, and the portal only keeps TransfuseR's own record.
import { randomInt } from 'crypto';
import { ApiError } from './errors';

const issuer = (process.env.OIDC_ISSUER ?? '').replace(/\/$/, '');
const adminBase = issuer.replace('/realms/', '/admin/realms/');

export const idpManaged = () => process.env.IDP_MANAGEMENT === 'keycloak' && issuer.includes('/realms/');
/** Where an administrator manages accounts when the provider is not managed here. */
export const idpAdminUrl = () => process.env.IDP_ADMIN_URL || null;

/** The password rules the bundled provider enforces (set by scripts/keycloak-setup.sh). Shown in the portal. */
export const PASSWORD_RULES = 'At least 12 characters with an upper-case letter, a lower-case letter, a number and a symbol. '
  + 'Not one of the last 3 passwords. Changed at least every 360 days.';

export type IdpAccount = { id: string; username: string; enabled: boolean; passwordChangeRequired: boolean };
type KcUser = { id: string; username: string; enabled?: boolean; requiredActions?: string[]; firstName?: string; lastName?: string; email?: string; [k: string]: unknown };
export type Profile = { firstName?: string | null; lastName?: string | null; email?: string | null; enabled?: boolean };

let token: { value: string; expires: number } | null = null;
async function accessToken(): Promise<string> {
  if (token && token.expires > Date.now() + 10_000) return token.value;
  const res = await fetch(`${issuer}/protocol/openid-connect/token`, {
    method: 'POST', cache: 'no-store',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'client_credentials', client_id: process.env.OIDC_CLIENT_ID ?? '', client_secret: process.env.OIDC_CLIENT_SECRET ?? '' }),
  });
  if (!res.ok) throw new ApiError(502, 'The sign-in service did not accept the application. Run scripts/keycloak-setup.sh.');
  const data = await res.json() as { access_token: string; expires_in: number };
  token = { value: data.access_token, expires: Date.now() + data.expires_in * 1000 };
  return token.value;
}

async function kc(path: string, init: { method?: string; json?: unknown } = {}): Promise<Response> {
  let res: Response;
  try {
    res = await fetch(`${adminBase}${path}`, {
      method: init.method ?? 'GET', cache: 'no-store',
      headers: { authorization: `Bearer ${await accessToken()}`, ...(init.json === undefined ? {} : { 'content-type': 'application/json' }) },
      body: init.json === undefined ? undefined : JSON.stringify(init.json),
    });
  } catch (err) {
    if (err instanceof ApiError) throw err;
    throw new ApiError(502, 'The sign-in service cannot be reached.');
  }
  if (res.status === 401) token = null;
  if (res.status === 403) throw new ApiError(502, 'The application may not manage sign-in accounts. Run scripts/keycloak-setup.sh.');
  return res;
}
async function fail(res: Response, what: string): Promise<never> {
  let detail = '';
  try { const b = await res.json() as { errorMessage?: string; error_description?: string; error?: string }; detail = b.errorMessage ?? b.error_description ?? b.error ?? ''; } catch { /* no body */ }
  if (/person-name-invalid/.test(detail)) detail = 'a name has a character that the sign-in service does not accept (letters, spaces, hyphens and apostrophes are fine)';
  if (/invalidPassword/i.test(detail)) detail = 'the password does not meet the password rules';
  if (res.status === 409) throw new ApiError(409, `${what}: ${detail || 'the username or the email is already used by another sign-in account'}.`);
  throw new ApiError(res.status === 400 ? 400 : 502, `${what}${detail ? `: ${detail}` : ''}.`);
}

const account = (u: KcUser): IdpAccount => ({ id: u.id, username: u.username.toLowerCase(), enabled: u.enabled !== false,
  passwordChangeRequired: (u.requiredActions ?? []).includes('UPDATE_PASSWORD') });

async function find(username: string): Promise<KcUser | null> {
  const res = await kc(`/users?exact=true&username=${encodeURIComponent(username)}`);
  if (!res.ok) await fail(res, 'The sign-in account could not be read');
  return ((await res.json()) as KcUser[])[0] ?? null;
}

/** Every sign-in account, by username. */
export async function idpAccounts(): Promise<Map<string, IdpAccount>> {
  const out = new Map<string, IdpAccount>();
  for (let first = 0; ; first += 500) {
    const res = await kc(`/users?first=${first}&max=500`);
    if (!res.ok) await fail(res, 'The sign-in accounts could not be read');
    const page = (await res.json()) as KcUser[];
    for (const u of page) out.set(u.username.toLowerCase(), account(u));
    if (page.length < 500) return out;
  }
}

/** A password that meets the rules, to be typed once: the person must choose their own at the next sign-in. */
export function temporaryPassword(): string {
  const letters = 'abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  let middle = '';
  for (let i = 0; i < 10; i++) middle += letters[randomInt(letters.length)];
  return `Tf-${middle}-${randomInt(10, 100)}!`;
}

/**
 * Create the sign-in account with a temporary password. Returns the password, which is not stored anywhere.
 * A demo account gets the shared demo password instead (not temporary, nothing to return): the demo has no password tools.
 */
export async function idpCreate(username: string, profile: Profile, fixedPassword?: string): Promise<string | null> {
  const password = fixedPassword ?? temporaryPassword();
  const res = await kc('/users', { method: 'POST', json: {
    username, enabled: profile.enabled !== false, emailVerified: true,
    firstName: profile.firstName ?? undefined, lastName: profile.lastName ?? undefined, email: profile.email ?? undefined,
    credentials: [{ type: 'password', value: password, temporary: !fixedPassword }],
  } });
  if (!res.ok) await fail(res, 'The sign-in account was not created');
  return fixedPassword ? null : password;
}

/** Change the name, the email or the enabled flag. Returns false when the person has no sign-in account here. */
export async function idpUpdate(username: string, profile: Profile): Promise<boolean> {
  const user = await find(username);
  if (!user) return false;
  const next: KcUser = { ...user };
  if (profile.firstName !== undefined) next.firstName = profile.firstName ?? '';
  if (profile.lastName !== undefined) next.lastName = profile.lastName ?? '';
  if (profile.email !== undefined) next.email = profile.email ?? '';
  if (profile.enabled !== undefined) next.enabled = profile.enabled;
  const res = await kc(`/users/${user.id}`, { method: 'PUT', json: next });
  if (!res.ok) await fail(res, 'The sign-in account was not updated');
  // A disabled person is signed out everywhere.
  if (profile.enabled === false) await kc(`/users/${user.id}/logout`, { method: 'POST' });
  return true;
}

/** The person must choose a new password at their next sign-in. */
export async function idpForcePasswordChange(username: string): Promise<void> {
  const user = await find(username);
  if (!user) throw new ApiError(404, 'This user has no sign-in account yet.');
  const res = await kc(`/users/${user.id}`, { method: 'PUT', json: { ...user, requiredActions: [...new Set([...(user.requiredActions ?? []), 'UPDATE_PASSWORD'])] } });
  if (!res.ok) await fail(res, 'The password change was not set');
}

/** Give the person a new temporary password (for a forgotten password). Creates nothing: the account must exist. */
export async function idpTemporaryPassword(username: string): Promise<string> {
  const user = await find(username);
  if (!user) throw new ApiError(404, 'This user has no sign-in account yet.');
  const password = temporaryPassword();
  const res = await kc(`/users/${user.id}/reset-password`, { method: 'PUT', json: { type: 'password', value: password, temporary: true } });
  if (!res.ok) await fail(res, 'The temporary password was not set');
  return password;
}

export async function idpExists(username: string): Promise<boolean> {
  return (await find(username)) !== null;
}

export async function idpDelete(username: string): Promise<void> {
  const user = await find(username);
  if (!user) return;
  const res = await kc(`/users/${user.id}`, { method: 'DELETE' });
  if (!res.ok && res.status !== 404) await fail(res, 'The sign-in account was not removed');
}
