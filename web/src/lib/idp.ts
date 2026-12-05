// Sign-in accounts. Two modes:
//  - Local sign-in (OIDC_ISSUER is empty): TransfuseR keeps the accounts itself. Passwords are hashed in the database
//    (see db/migrations/070_local_signin.sql) and the user portal creates accounts, issues temporary passwords and
//    forces password changes.
//  - Single sign-on (OIDC_ISSUER is set, for example Microsoft Entra ID): the accounts and the password rules belong
//    to that provider, and the portal only keeps TransfuseR's own record of each user.
import { randomInt } from 'crypto';
import type { Db } from './db';
import { ApiError } from './errors';

/** True when TransfuseR keeps the sign-in accounts itself. */
export const idpManaged = () => !(process.env.OIDC_ISSUER ?? '').trim();
/** Where an administrator manages accounts when the provider is not managed here. */
export const idpAdminUrl = () => process.env.IDP_ADMIN_URL || null;

/** The password rules the local sign-in enforces (db/migrations/070_local_signin.sql). Shown in the portal. */
export const PASSWORD_RULES = 'At least 12 characters with an upper-case letter, a lower-case letter, a number and a symbol. '
  + 'Not one of the last 3 passwords. Changed at least every 360 days.';

export type IdpAccount = { exists: boolean; passwordChangeRequired: boolean };

/** Every local sign-in account the signed-in user may see, by user id. */
export async function idpAccounts(db: Db): Promise<Map<string, IdpAccount>> {
  const rows = (await db.query('select user_id, must_change, expired from transfuser.local_account_status()')).rows as
    { user_id: string; must_change: boolean; expired: boolean }[];
  return new Map(rows.map(r => [r.user_id, { exists: true, passwordChangeRequired: r.must_change || r.expired }]));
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
export async function idpCreate(db: Db, userId: string, fixedPassword?: string): Promise<string | null> {
  const password = fixedPassword ?? temporaryPassword();
  await db.query('select transfuser.local_set_password($1, $2, $3)', [userId, password, !fixedPassword]);
  return fixedPassword ? null : password;
}

export async function idpExists(db: Db, userId: string): Promise<boolean> {
  return (await db.query('select 1 from transfuser.local_account_status() where user_id = $1', [userId])).rows.length > 0;
}

/** The person must choose a new password at their next sign-in. */
export async function idpForcePasswordChange(db: Db, userId: string): Promise<void> {
  if (!(await idpExists(db, userId))) throw new ApiError(404, 'This user has no sign-in account yet.');
  await db.query('select transfuser.local_force_change($1)', [userId]);
}

/** Give the person a new temporary password (for a forgotten password). The account must exist. */
export async function idpTemporaryPassword(db: Db, userId: string): Promise<string> {
  if (!(await idpExists(db, userId))) throw new ApiError(404, 'This user has no sign-in account yet.');
  const password = temporaryPassword();
  await db.query('select transfuser.local_set_password($1, $2, true)', [userId, password]);
  return password;
}
