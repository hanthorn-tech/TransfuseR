import { getServerSession } from 'next-auth';
import { createRemoteJWKSet, jwtVerify } from 'jose';
import { redirect } from 'next/navigation';
import { authOptions, localSignIn, oidcDiscovery, registerLogin } from './auth';
import { withUser } from './db';
import type { CurrentUser } from './perms';

async function loadUser(userId: string): Promise<CurrentUser | null> {
  return withUser(userId, async db => {
    const u = await db.query('select id, username, display_name, active, is_demo from transfuser.app_user where id = $1', [userId]);
    if (!u.rows.length || !u.rows[0].active) return null;
    const g = await db.query('select id, role, agency_id, facility_id from transfuser.user_grant where user_id = $1', [userId]);
    return { id: userId, username: u.rows[0].username, displayName: u.rows[0].display_name ?? u.rows[0].username, isDemo: u.rows[0].is_demo === true, grants: g.rows };
  });
}

let jwks: ReturnType<typeof createRemoteJWKSet> | null = null;

/** API clients may send the provider's access token instead of the session cookie. */
async function userFromBearer(header: string): Promise<CurrentUser | null> {
  try {
    const conf = await oidcDiscovery();
    jwks ??= createRemoteJWKSet(new URL(conf.jwks_uri));
    const { payload } = await jwtVerify(header.slice(7), jwks, { issuer: conf.issuer });
    const clientId = process.env.OIDC_CLIENT_ID;
    const audience = Array.isArray(payload.aud) ? payload.aud : [payload.aud];
    if (payload.azp !== clientId && !audience.includes(clientId)) return null;
    if (!payload.sub) return null;
    const login = await registerLogin(payload as { sub: string; name?: string; preferred_username?: string; email?: string });
    return login.active ? loadUser(login.userId) : null;
  } catch {
    return null;
  }
}

/** The signed-in, active user with their grants, or null. Grants are read from the database on every request. */
export async function getCurrentUser(request?: Request): Promise<CurrentUser | null> {
  const header = request?.headers.get('authorization');
  if (!localSignIn() && header?.toLowerCase().startsWith('bearer ')) return userFromBearer(header);
  const session = await getServerSession(authOptions);
  const uid = (session as { uid?: string } | null)?.uid;
  return uid ? loadUser(uid) : null;
}

/** For pages: the current user, or a redirect to the sign-in page. */
export async function requireUser(): Promise<CurrentUser> {
  const user = await getCurrentUser();
  if (!user) redirect('/login');
  return user;
}
