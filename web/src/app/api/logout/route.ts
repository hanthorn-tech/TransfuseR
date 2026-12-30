import { NextResponse, type NextRequest } from 'next/server';
import { getToken } from 'next-auth/jwt';
import { localSignIn, oidcDiscovery } from '@/lib/auth';
import { resetDemo } from '@/lib/demo';

// Sign out of TransfuseR and of the OIDC provider (RP-initiated logout), so the next sign-in asks for credentials.
export async function GET(request: NextRequest) {
  const base = (process.env.NEXTAUTH_URL ?? '').replace(/\/$/, '');
  const token = await getToken({ req: request, secret: process.env.NEXTAUTH_SECRET });
  let target = `${base}/login`;
  try {
    if (localSignIn()) throw new Error('local sign-in: no provider to sign out of');
    const conf = await oidcDiscovery();
    if (conf.end_session_endpoint && token?.idToken) {
      const url = new URL(conf.end_session_endpoint);
      url.searchParams.set('id_token_hint', String(token.idToken));
      url.searchParams.set('post_logout_redirect_uri', `${base}/login`);
      target = url.toString();
    }
  } catch { /* provider not reachable: sign out locally only */ }
  if (token?.uid) await resetDemo(String(token.uid));   // only a demo account, and only with DEMO_NO_PASSWORD=1
  const response = NextResponse.redirect(target);
  // Behind HTTPS the session cookie is "__Secure-" prefixed, and a browser only accepts a change to such a cookie when it is marked Secure.
  for (const cookie of request.cookies.getAll()) {
    if (!cookie.name.includes('next-auth.session-token')) continue;
    response.cookies.set(cookie.name, '', { expires: new Date(0), maxAge: 0, path: '/', httpOnly: true, sameSite: 'lax', secure: /^__(Secure|Host)-/.test(cookie.name) });
  }
  return response;
}
