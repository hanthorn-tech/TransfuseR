// Sign-in. With OIDC_ISSUER set, people sign in at that OIDC provider; the application needs only the issuer URL,
// the client ID and the client secret, and everything else comes from the provider's discovery document.
// Without it, TransfuseR signs people in itself with a username and password (db/migrations/070_local_signin.sql).
import type { NextAuthOptions } from 'next-auth';
import CredentialsProvider from 'next-auth/providers/credentials';
import { pool } from './db';

const issuer = (process.env.OIDC_ISSUER ?? '').replace(/\/$/, '');

type Claims = { sub: string; name?: string; preferred_username?: string; email?: string; given_name?: string; family_name?: string };

/** Record the verified user in the database and return the TransfuseR user id. */
export async function registerLogin(claims: Claims): Promise<{ userId: string; active: boolean; username: string }> {
  const username = claims.preferred_username ?? claims.email ?? claims.sub;
  const res = await pool.query('select user_id, active from transfuser.login_user($1, $2, $3, $4, $5, $6, $7)',
    [claims.sub, username, claims.email ?? null, claims.name ?? null, process.env.BOOTSTRAP_ADMIN_USERNAME || null,
      claims.given_name ?? null, claims.family_name ?? null]);
  return { userId: res.rows[0].user_id, active: res.rows[0].active, username };
}

/** Local sign-in: true when no external OIDC provider is configured. */
export const localSignIn = () => !issuer;

const localProvider = CredentialsProvider({
  id: 'local',
  name: 'Username and password',
  credentials: { username: { label: 'Username', type: 'text' }, password: { label: 'Password', type: 'password' } },
  async authorize(credentials) {
    const username = String(credentials?.username ?? '').trim();
    const password = String(credentials?.password ?? '');
    if (!username || !password) return null;
    const res = await pool.query('select user_id, status from transfuser.local_login($1, $2)', [username, password]);
    const row = res.rows[0] as { user_id: string | null; status: string } | undefined;
    // The messages below reach the sign-in form through the error code; a wrong username and a wrong password look the same.
    if (row?.status === 'locked') throw new Error('locked');
    if (row?.status === 'change_required') throw new Error('change_required');
    if (!row || row.status !== 'ok' || !row.user_id) return null;
    return { id: row.user_id, name: username };
  },
});

/** The demo without a password (DEMO_NO_PASSWORD=1): the database opens demo accounts only, and never one with the Admin role. */
const demoProvider = CredentialsProvider({
  id: 'demo',
  name: 'Demo user type',
  credentials: { username: { label: 'User type', type: 'text' } },
  async authorize(credentials) {
    const username = String(credentials?.username ?? '');
    const id = (await pool.query('select transfuser.demo_login($1) as id', [username])).rows[0]?.id as string | null;
    return id ? { id, name: username } : null;
  },
});

const oidcProvider = {
      id: 'oidc',
      name: 'Single sign-on',
      type: 'oauth' as const,
      wellKnown: `${issuer}/.well-known/openid-configuration`,
      clientId: process.env.OIDC_CLIENT_ID,
      clientSecret: process.env.OIDC_CLIENT_SECRET,
      idToken: true,
      checks: ['pkce', 'state'] as ('pkce' | 'state')[],
      authorization: { params: { scope: 'openid profile email' } },
      profile(profile: Claims) {
        return { id: profile.sub, name: profile.name ?? profile.preferred_username ?? null, email: profile.email ?? null };
      },
};

export const authOptions: NextAuthOptions = {
  providers: !localSignIn() ? [oidcProvider] : process.env.DEMO_NO_PASSWORD === '1' ? [localProvider, demoProvider] : [localProvider],
  session: { strategy: 'jwt', maxAge: 8 * 60 * 60 },
  pages: { signIn: '/login' },
  callbacks: {
    async jwt({ token, user, account, profile }) {
      if ((account?.provider === 'local' || account?.provider === 'demo') && user) {
        token.uid = user.id;
      } else if (account && profile) {
        const login = await registerLogin(profile as Claims);
        token.uid = login.userId;
        token.idToken = account.id_token;
      }
      return token;
    },
    async session({ session, token }) {
      (session as { uid?: string }).uid = token.uid as string | undefined;
      return session;
    },
  },
};

type Discovery = { issuer: string; jwks_uri: string; end_session_endpoint?: string };
let discovery: Promise<Discovery> | null = null;
export function oidcDiscovery(): Promise<Discovery> {
  discovery ??= fetch(`${issuer}/.well-known/openid-configuration`, { cache: 'no-store' }).then(r => {
    if (!r.ok) throw new Error(`OIDC discovery failed: ${r.status}`);
    return r.json() as Promise<Discovery>;
  }).catch(err => { discovery = null; throw err; });
  return discovery;
}
