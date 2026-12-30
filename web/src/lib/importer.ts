// The web side of PCR imports. The web application never writes imported PCRs itself: it checks who is asking, reads the
// uploaded files, and hands them to the import service (r/import/service.R), which runs on this machine only, checks the
// person again, and imports. Server only.
import { ApiError } from './errors';
import { capabilities, type CurrentUser } from './perms';

/** The 11 standard import files (docs/import-formats.md). response.csv is needed in every import; the others are optional. */
export const IMPORT_FILES = ['response', 'patient', 'patient_impression', 'patient_history', 'patient_medication', 'patient_allergies',
  'vitals', 'medications', 'treatment', 'airway', 'arrest'] as const;
export const MAX_FILE_MB = 25;

/** Importing PCRs is for Data Entry and Admin (any role that enters EMS data, for one agency or all). Demo accounts cannot upload files. */
export function requireImporter(user: CurrentUser) {
  if (!capabilities(user).emsWrite) throw new ApiError(403, 'Importing PCRs needs Data Entry or Admin access.');
  if (user.isDemo) throw new ApiError(403, 'File upload is turned off in the demo.');
}

export async function callImporter(path: '/check' | '/run' | '/cancel', payload: Record<string, unknown>): Promise<Record<string, unknown>> {
  const url = process.env.IMPORT_URL, token = process.env.IMPORT_TOKEN;
  if (!url || !token) throw new ApiError(503, 'The import service is not set up on this server.');
  let res: Response;
  try {
    res = await fetch(`${url}${path}`, {
      method: 'POST', cache: 'no-store', signal: AbortSignal.timeout(15 * 60 * 1000),
      headers: { 'content-type': 'application/json', 'x-import-token': token }, body: JSON.stringify(payload),
    });
  } catch {
    throw new ApiError(503, 'The import service is not running. Ask the administrator of this server.');
  }
  const data = await res.json().catch(() => ({}));
  // A rejected token is a set-up problem on the server, not the person's fault.
  if (!res.ok) throw new ApiError(res.status === 401 ? 503 : res.status, (data as { error?: string }).error ?? 'The import failed.');
  return data as Record<string, unknown>;
}
