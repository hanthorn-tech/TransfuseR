import { api } from '@/lib/api';
import { capabilities } from '@/lib/perms';

export const GET = api(async user => ({ ...user, capabilities: capabilities(user) }));
