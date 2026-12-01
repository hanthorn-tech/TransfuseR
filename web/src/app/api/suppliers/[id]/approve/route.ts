import { api } from '@/lib/api';
import { approveSupplier } from '@/lib/services';

export const POST = api(async (user, _request, { id }) => approveSupplier(user, id));
