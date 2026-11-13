import { api } from '@/lib/api';
import { getRefs } from '@/lib/services';

export const GET = api(async user => getRefs(user));
