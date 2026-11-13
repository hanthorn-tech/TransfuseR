import { NextResponse } from 'next/server';
import { ApiError, describeError } from './errors';
import type { CurrentUser } from './perms';
import { getCurrentUser } from './session';

type Ctx = { params: Promise<Record<string, string>> };
type Handler = (user: CurrentUser, request: Request, params: Record<string, string>) => Promise<unknown>;

/** Wrap an API route: require a signed-in user, run the handler, turn errors into JSON responses. */
export function api(handler: Handler) {
  return async (request: Request, ctx: Ctx) => {
    try {
      const user = await getCurrentUser(request);
      if (!user) throw new ApiError(401, 'Sign in first.');
      const result = await handler(user, request, ctx?.params ? await ctx.params : {});
      return NextResponse.json(result ?? { ok: true });
    } catch (err) {
      const { status, message, details } = describeError(err);
      return NextResponse.json({ error: message, details }, { status });
    }
  };
}

export async function body(request: Request): Promise<Record<string, unknown>> {
  try {
    const data = await request.json();
    if (data && typeof data === 'object' && !Array.isArray(data)) return data as Record<string, unknown>;
  } catch { /* fall through */ }
  throw new ApiError(400, 'The request body must be a JSON object.');
}
