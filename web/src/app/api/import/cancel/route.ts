import { api, body } from '@/lib/api';
import { callImporter, requireImporter } from '@/lib/importer';

// POST /api/import/cancel {upload_id}   deletes files that were checked but are not to be imported.
export const POST = api(async (user, request) => {
  requireImporter(user);
  const { upload_id } = await body(request);
  return callImporter('/cancel', { user: user.username, upload_id: String(upload_id ?? '') });
});
