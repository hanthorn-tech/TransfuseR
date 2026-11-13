import { api } from '@/lib/api';
import { createReportUrl } from '@/lib/services';

export const POST = api(async user => ({ url: await createReportUrl(user) }));
