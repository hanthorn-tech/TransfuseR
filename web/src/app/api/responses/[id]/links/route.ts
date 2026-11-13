import { api, body } from '@/lib/api';
import { linkCandidates, linkResponses, unlinkResponse } from '@/lib/services';

// GET     PCRs that could be the same patient (?number= searches by an exact PCR or incident number)
// POST    { other_id }  link this PCR to that PCR's patient
// DELETE  take this PCR out of its patient case
export const GET = api(async (user, request, { id }) => linkCandidates(user, id, new URL(request.url).searchParams.get('number')?.trim() || undefined));
export const POST = api(async (user, request, { id }) => linkResponses(user, id, String((await body(request)).other_id ?? '')));
export const DELETE = api(async (user, _request, { id }) => unlinkResponse(user, id));
