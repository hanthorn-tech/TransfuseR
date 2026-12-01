import { api } from '@/lib/api';
import { followupCandidates } from '@/lib/services';

// The patients waiting for a follow-up at one hospital: the pick lists of the new follow-up form.
export const GET = api(async (user, request) => followupCandidates(user, new URL(request.url).searchParams.get('facility_id') ?? ''));
