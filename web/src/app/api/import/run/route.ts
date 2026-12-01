import { api, body } from '@/lib/api';
import { callImporter, requireImporter } from '@/lib/importer';

// POST /api/import/run {upload_id}   imports files that were checked. The files are deleted afterwards.
export const POST = api(async (user, request) => {
  requireImporter(user);
  const { upload_id } = await body(request);
  return callImporter('/run', { user: user.username, upload_id: String(upload_id ?? '') });
});
