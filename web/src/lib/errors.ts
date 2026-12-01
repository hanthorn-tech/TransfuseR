export class ApiError extends Error {
  constructor(public status: number, message: string, public details?: unknown) {
    super(message);
  }
}
export const forbidden = (message = 'You do not have permission to do that.') => new ApiError(403, message);
export const notFound = (message = 'Not found, or you do not have access to it.') => new ApiError(404, message);
export const badRequest = (message: string, details?: unknown) => new ApiError(400, message, details);

/** Turn any thrown value into a status and a message that is safe to show. */
export function describeError(err: unknown): { status: number; message: string; details?: unknown } {
  if (err instanceof ApiError) return { status: err.status, message: err.message, details: err.details };
  const pg = err as { code?: string; message?: string; constraint?: string };
  switch (pg?.code) {
    case '42501': return { status: 403, message: 'You do not have permission to do that.' };
    case '23514': return { status: 400, message: pg.message ?? 'A value is not allowed.' };
    // A unique index reports "duplicate key value"; a rule written for people (raised with the same code) carries its own message.
    case '23505': return { status: 409, message: pg.message && !pg.message.startsWith('duplicate key') ? pg.message : 'A record with the same key already exists.' };
    case '23503': return { status: 400, message: 'A linked record does not exist, or is still in use.' };
    case '23502': return { status: 400, message: 'A required value is missing.' };
    case '22P02': case '22007': case '22003': return { status: 400, message: 'A value has the wrong format.' };
  }
  console.error(err);
  return { status: 500, message: 'Something went wrong on the server.' };
}
