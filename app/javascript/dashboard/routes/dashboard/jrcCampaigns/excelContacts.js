const clean = value => String(value ?? '').trim();
const normalize = value =>
  clean(value)
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]/g, '');

export function checkContactLimit(size) {
  if (size > 10000) throw Error('contact_limit');
}

export function excelContacts([header = [], ...rows]) {
  const columns = header.map(normalize);
  const find = names => columns.findIndex(key => names.includes(key));
  const phone = find([
    'telefone',
    'celular',
    'phone',
    'phonenumber',
    'npessoal',
    'numeropessoal',
    'whatsapp',
  ]);
  const name = find(['nome', 'name', 'nomecompleto']);
  const email = find(['email']);
  const variables = new Map();
  header.forEach((value, index) => {
    const key = clean(value).match(/^\{\{?\s*([1-9]\d?)\s*\}\}$/)?.[1];
    if (!key) return;
    if (variables.has(key)) throw Error('columns');
    variables.set(key, index);
  });
  if (phone < 0 && email < 0) throw Error('columns');
  const entries = [];
  const skipped = [];
  const seen = new Set();
  rows.forEach((row, i) => {
    if (!row.some(clean)) return;
    checkContactLimit(entries.length + skipped.length + 1);
    const digits = clean(row[phone]).replace(/\D/g, '');
    const local =
      digits.length === 13 && digits.startsWith('55')
        ? digits.slice(2)
        : digits;
    const address = clean(row[email]);
    const valid = /^[1-9]\d9\d{8}$/.test(local);
    const data = {};
    variables.forEach((index, key) => {
      data['v' + key] = clean(row[index]);
    });
    if (
      (phone >= 0 && (!valid || seen.has(local))) ||
      (phone < 0 && !address) ||
      Object.values(data).some(v => !v || v.length > 1024)
    ) {
      skipped.push(i + 2);
      return;
    }
    seen.add(local);
    entries.push({
      phone: valid ? '+55' + local : '',
      name: clean(row[name]) || data.v1 || '',
      email: address,
      ...(variables.size ? { excel_variables: data } : {}),
    });
  });
  return { entries, skipped };
}

export async function readContacts(file) {
  if (file.size > 5 * 1024 * 1024) throw Error('size');
  const { default: readExcel } = await import('read-excel-file');
  return excelContacts(
    await readExcel(file, { ignoreEmptyRows: false, trim: true })
  );
}
