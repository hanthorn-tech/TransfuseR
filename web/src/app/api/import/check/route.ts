import { api } from '@/lib/api';
import { ApiError } from '@/lib/errors';
import { IMPORT_FILES, MAX_FILE_MB, callImporter, requireImporter } from '@/lib/importer';

// POST /api/import/check   a form upload: each file under the name of the standard file it is (response, vitals, ...,
// or column_map), and `source`, the name of the ePCR software. Checks the files and returns what an import would do.
export const POST = api(async (user, request) => {
  requireImporter(user);
  let form: FormData;
  try { form = await request.formData(); } catch { throw new ApiError(400, 'Send the files as a form upload.'); }
  const files: Record<string, string> = {};
  let columnMap: string | undefined;
  for (const [key, value] of form.entries()) {
    if (typeof value === 'string') continue;
    if (!/\.csv$/i.test(value.name)) throw new ApiError(400, `${value.name}: only .csv files can be imported.`);
    if (value.size > MAX_FILE_MB * 1024 * 1024) throw new ApiError(413, `${value.name} is larger than ${MAX_FILE_MB} MB.`);
    if (key !== 'column_map' && !(IMPORT_FILES as readonly string[]).includes(key)) throw new ApiError(400, `${value.name}: choose which of the standard files it is.`);
    if (files[key] !== undefined || (key === 'column_map' && columnMap !== undefined)) throw new ApiError(400, `Two files are set as ${key}.csv.`);
    let text: string;
    try { text = new TextDecoder('utf-8', { fatal: true }).decode(await value.arrayBuffer()); } catch { throw new ApiError(400, `${value.name} is not UTF-8 text. Save it as "CSV UTF-8".`); }
    if (text.includes('\u0000')) throw new ApiError(400, `${value.name} is not a text file.`);
    if (key === 'column_map') columnMap = text; else files[key] = text;
  }
  if (!files.response) throw new ApiError(400, 'response.csv is needed in every import: it holds the agency, the times and the PCR number.');
  const source = String(form.get('source') ?? '').trim().slice(0, 80);
  return callImporter('/check', { user: user.username, source, files, ...(columnMap !== undefined ? { column_map: columnMap } : {}) });
});
