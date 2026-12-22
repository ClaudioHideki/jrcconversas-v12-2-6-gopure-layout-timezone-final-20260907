const MAX_BYTES = 5 * 1024 * 1024;

async function office(bytes, word) {
  const { unzipSync, strFromU8 } = await import('fflate');
  let size = 0;
  const entries = unzipSync(bytes, {
    filter(entry) {
      size += entry.originalSize;
      if (size > 20 * 1024 * 1024) throw new Error('size');
      return word && entry.name === 'word/document.xml';
    },
  });
  if (!word) {
    const { default: read } = await import('read-excel-file');
    const sheets = await read(bytes.buffer, { getSheets: true });
    const lines = [];
    // Read sequentially to bound memory even for many sheets.
    await sheets.reduce(async (previous, { name }) => {
      await previous;
      const rows = await read(bytes.buffer, { sheet: name });
      lines.push(...rows.map(row => row.join(' | ')));
    }, Promise.resolve());
    return lines.join('\n');
  }
  const xml = strFromU8(entries['word/document.xml']);
  if (xml.includes('<!DOCTYPE')) throw new Error('xml');
  const doc = new DOMParser().parseFromString(xml, 'application/xml');
  return Array.from(doc.getElementsByTagNameNS('*', 'p'), p =>
    Array.from(p.getElementsByTagNameNS('*', 't'), t => t.textContent).join('')
  ).join('\n');
}

async function pdf(bytes) {
  const { getDocument, GlobalWorkerOptions } = await import('pdfjs-dist');
  const worker = await import('pdfjs-dist/build/pdf.worker.min.mjs?url');
  GlobalWorkerOptions.workerSrc = worker.default;
  const task = getDocument({ data: bytes, isEvalSupported: false });
  try {
    const doc = await task.promise;
    if (doc.numPages > 100) throw new Error('pages');
    const pages = [];
    await Array.from({ length: doc.numPages }).reduce(
      async (previous, _, index) => {
        await previous;
        const i = index + 1;
        const page = await doc.getPage(i);
        const { items } = await page.getTextContent();
        pages.push(
          items
            .map(item => (item.str || '') + (item.hasEOL ? '\n' : ' '))
            .join('')
        );
        page.cleanup();
      },
      Promise.resolve()
    );
    return pages.join('\n');
  } finally {
    await task.destroy();
  }
}

export async function extractSource(file) {
  if (!file.size || file.size > MAX_BYTES) throw new Error('size');
  const bytes = new Uint8Array(await file.arrayBuffer());
  const ext = file.name.split('.').pop().toLowerCase();
  let content;
  if (['txt', 'csv'].includes(ext)) {
    content = new TextDecoder('utf-8', { fatal: true }).decode(bytes);
  } else if (['docx', 'xlsx'].includes(ext)) {
    content = await office(bytes, ext === 'docx');
  } else if (ext === 'pdf') {
    content = await pdf(bytes);
  } else {
    throw new Error('format');
  }
  const body = content.trim();
  if (!body || body.includes('\0') || body.length > 20000)
    throw new Error('content');
  return body;
}
