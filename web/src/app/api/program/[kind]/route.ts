import { api, body } from '@/lib/api';
import { notFound } from '@/lib/errors';
import { listProgram, saveProgram } from '@/lib/services';

const kindOf = (k: string) => { if (k !== 'annual' && k !== 'monthly') throw notFound(); return k; };
export const GET = api(async (user, _request, { kind }) => listProgram(user, kindOf(kind)));
export const POST = api(async (user, request, { kind }) => ({ id: await saveProgram(user, kindOf(kind), null, await body(request)) }));
