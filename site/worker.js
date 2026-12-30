// Cloudflare Worker that serves this folder on transfuser.app, which it shares with the web application.
// It runs only on the routes "/", "/index.html", "/site.css" and each page here; every other address goes straight to the app.
// Someone with a session cookie gets the app at "/", as before; everyone else gets the landing page.
// SITE_COMMIT is the full commit ID to serve. To publish a change, push it and set SITE_COMMIT to the new commit.
const FILES = new Set(['index.html', 'site.css', 'metrics.html', 'demo.html', 'install.html', 'security.html', 'about.html', 'license.html']);
const SOURCE = 'https://raw.githubusercontent.com/hanthorn-tech/TransfuseR';

export default {
  async fetch(request, env) {
    const path = new URL(request.url).pathname;
    const name = path === '/' ? 'index.html' : path.slice(1);
    const read = request.method === 'GET' || request.method === 'HEAD';
    const signedIn = (request.headers.get('cookie') ?? '').includes('next-auth.session-token');
    if (!read || !FILES.has(name) || (path === '/' && signedIn)) return fetch(request);

    let file;
    try {
      file = await fetch(`${SOURCE}/${env.SITE_COMMIT}/site/${name}`, { cf: { cacheEverything: true, cacheTtlByStatus: { '200-299': 2592000, '300-599': 0 } } });
    } catch { /* handled below */ }
    if (!file?.ok) return path === '/' ? fetch(request) : new Response('This page is not available right now.', { status: 503 });

    return new Response(request.method === 'HEAD' ? null : file.body, {
      headers: {
        'content-type': name.endsWith('.css') ? 'text/css; charset=utf-8' : 'text/html; charset=utf-8',
        // "/" depends on the cookie, so it is never stored.
        'cache-control': path === '/' ? 'private, no-store' : 'public, max-age=300',
        'strict-transport-security': 'max-age=31536000',
        'x-content-type-options': 'nosniff',
        'x-frame-options': 'DENY',
        'referrer-policy': 'strict-origin-when-cross-origin',
      },
    });
  },
};
