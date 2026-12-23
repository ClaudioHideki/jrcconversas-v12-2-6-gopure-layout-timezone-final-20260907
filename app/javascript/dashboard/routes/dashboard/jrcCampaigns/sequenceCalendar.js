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
export const LIMIT = 10000;
const SIZE = 100;
const delay = ms =>
  new Promise(resolve => {
    setTimeout(resolve, ms);
  });
const clock = /^(?:[01]\d|2[0-3]):[0-5]\d$/;

function checkRow(offer, report) {
  const date = new Date(offer.date);
  if (
    !/^\d{4}-\d{2}-\d{2}$/.test(offer.date) ||
    Number.isNaN(date.getTime()) ||
    date.toISOString().slice(0, 10) !== offer.date
  )
    report('date', 'badDate');
  ['start', 'end', 'live'].forEach(field => {
    if (field === 'live' && !offer.live) return;
    if (!clock.test(offer[field])) report(field, 'badTime');
  });
  if (
    clock.test(offer.end) &&
    clock.test(offer.start) &&
    offer.end <= offer.start
  )
    report('end', 'badEnd');
  if (/[{}\r\n]/.test(offer.product)) report('product', 'badProduct');
  ['url', 'instagram'].forEach(field => {
    if (!offer[field] && !(field === 'instagram' && offer.live)) return;
    try {
      const url = new URL(offer[field]);
      if (
        !/^https:\/\//i.test(offer[field]) ||
        url.username ||
        url.password ||
        /[{}\s]/.test(offer[field])
      )
        report(field, 'badUrl');
    } catch {
      report(field, 'badUrl');
    }
  });
}

export async function parseCalendar(sheet, progress, tr) {
  const [header = [], ...rows] = sheet;
  const names = header.map(v =>
    String(v)
      .trim()
      .toLowerCase()
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
  );
  const columns = Object.keys(fields);
  const issues = [];
  keys.forEach((key, i) => {
    if (i < 5 && !names.includes(key))
      issues.push(tr('missing', { field: tr(columns[i]) }));
    if (names.indexOf(key) !== names.lastIndexOf(key))
      issues.push(tr('repeated', { field: tr(columns[i]) }));
  });
  if (issues.length) return { issues };
  const records = rows
    .map((row, i) => ({ row, line: i + 2 }))
    .filter(({ row }) => row.some(v => String(v ?? '').trim()));
  const total = records.length;
  if (!total || total > LIMIT)
    return { issues: [tr(total ? 'tooMany' : 'emptyFile', { total })] };
  const offers = [];
  const lines = [];
  for (let i = 0; i < total; i += SIZE) {
    records.slice(i, i + SIZE).forEach(({ row, line }) => {
      const offer = Object.fromEntries(
        columns.map((key, k) => [
          key,
          cell(row[names.indexOf(keys[k])], fields[key]),
        ])
      );
      checkRow(offer, (field, reason) =>
        issues.push(
          tr('rowError', { line, field: tr(field), reason: tr(reason) })
        )
      );
      offers.push(offer);
      lines.push(line);
    });
    progress('validating', offers.length, total);
    // eslint-disable-next-line no-await-in-loop
    await delay(0);
  }
  return { issues, offers, lines };
}

export async function calendar(file, progress, tr) {
  if (!/\.xlsx$/i.test(file.name)) return { issues: [tr('badFile')] };
  const { default: readExcel } = await import('read-excel-file');
  return parseCalendar(await readExcel(file), progress, tr);
}

export async function prepareCalendar(api, draft, progress, id, active) {
  const total = draft.offers.length;
  if (total <= 60) return api.createSequence(draft);
  const part = async offset => {
    const offers = draft.offers.slice(offset, offset + SIZE);
    const { data } = await api.createSequence({
      ...draft,
      offers,
      batch: { id, offset, total },
    });
    if (
      data.received &&
      data.received === offset + offers.length &&
      data.received < total
    ) {
      progress('uploading', data.received, total);
      return part(data.received);
    }
    return data;
  };
  progress('uploading', 0, total);
  let result = await part(0);
  const deadline = Date.now() + 60 * 60 * 1000;
  while (
    !result.sequence_id &&
    !result.error &&
    active() &&
    Date.now() < deadline
  ) {
    progress('preparing', result.done, total);
    // eslint-disable-next-line no-await-in-loop
    await delay(1500);
    // eslint-disable-next-line no-await-in-loop
    result = (await api.sequences({ upload: id })).data;
  }
  if (result.error) return { error: result.error };
  if (!result.sequence_id) return {};
  return api.sequences({ sequence_id: result.sequence_id });
}
