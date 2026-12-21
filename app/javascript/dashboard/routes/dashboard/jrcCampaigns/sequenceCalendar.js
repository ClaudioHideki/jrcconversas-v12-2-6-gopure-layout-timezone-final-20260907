export const fields = {
  date: 'date',
  start: 'time',
  end: 'time',
  product: 'text',
  url: 'url',
  price: 'text',
  original: 'text',
  live: 'time',
  instagram: 'url',
};
const keys = [
  'data',
  'inicio',
  'fim',
  'produto',
  'link',
  'preco',
  'original',
  'live',
  'instagram',
];
function cell(value, type) {
  if (value instanceof Date) {
    const iso = value.toISOString();
    return type === 'time' ? iso.slice(11, 16) : iso.slice(0, 10);
  }
  if (type === 'time' && typeof value === 'number' && value >= 0 && value < 1) {
    return new Date(Math.round(value * 1440) * 60000)
      .toISOString()
      .slice(11, 16);
  }
  const text = String(value ?? '').trim();
  if (type === 'date')
    return text.replace(/^(\d\d)\/(\d\d)\/(\d{4})$/, '$3-$2-$1');
  if (type === 'time') return text.replace(/^(\d):/, '0$1:');
  return text;
}
export async function calendar(file) {
  const { default: readExcel } = await import('read-excel-file');
  const [header, ...rows] = await readExcel(file);
  const names = header.map(v =>
    String(v)
      .trim()
      .toLowerCase()
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
  );
  if (
    !rows.length ||
    rows.length > 60 ||
    keys.slice(0, 5).some(k => !names.includes(k))
  )
    throw new Error();
  return rows.map(row =>
    Object.fromEntries(
      Object.entries(fields).map(([key, type], i) => [
        key,
        cell(row[names.indexOf(keys[i])], type),
      ])
    )
  );
}
