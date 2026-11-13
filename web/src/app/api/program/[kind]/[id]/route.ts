import { api, body } from '@/lib/api';
import { notFound } from '@/lib/errors';
import { deleteProgram, getProgram, saveProgram } from '@/lib/services';

const kindOf = (k: string) => { if (k !== 'annual' && k !== 'monthly') throw notFound(); return k; };
export const GET = api(async (user, _request, { kind, id }) => getProgram(user, kindOf(kind), id));
export const PUT = api(async (user, request, { kind, id }) => ({ id: await saveProgram(user, kindOf(kind), id, await body(request)) }));
export const DELETE = api(async (user, _request, { kind, id }) => deleteProgram(user, kindOf(kind), id));
