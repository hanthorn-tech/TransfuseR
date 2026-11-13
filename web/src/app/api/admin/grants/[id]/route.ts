import { api } from '@/lib/api';
import { removeGrant } from '@/lib/services';

export const DELETE = api(async (user, _request, { id }) => removeGrant(user, id));
