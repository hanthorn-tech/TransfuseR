// OIDC sign-in. The application needs only the issuer URL, the client ID and the client secret;
// everything else comes from the provider's discovery document.
import type { NextAuthOptions } from 'next-auth';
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

export const authOptions: NextAuthOptions = {
  providers: [
    {
      id: 'oidc',
      name: 'Single sign-on',
      type: 'oauth',
      wellKnown: `${issuer}/.well-known/openid-configuration`,
      clientId: process.env.OIDC_CLIENT_ID,
      clientSecret: process.env.OIDC_CLIENT_SECRET,
      idToken: true,
      checks: ['pkce', 'state'],
      authorization: { params: { scope: 'openid profile email' } },
      profile(profile: Claims) {
        return { id: profile.sub, name: profile.name ?? profile.preferred_username ?? null, email: profile.email ?? null };
      },
    },
  ],
  session: { strategy: 'jwt', maxAge: 8 * 60 * 60 },
  pages: { signIn: '/login' },
  callbacks: {
    async jwt({ token, account, profile }) {
      if (account && profile) {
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
