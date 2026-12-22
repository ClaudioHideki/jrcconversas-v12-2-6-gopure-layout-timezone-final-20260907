import { describe, expect, it, vi } from 'vitest';
import { parseContactFile } from '../contactListParser';
import { excelContacts } from '../excelContacts';
import { importContacts } from '../importContacts';

describe('campaign imports', () => {
  const header = ['Telefone', '{{1}}', '{{2}}', '{{3}}'];
  const rows = Array.from({ length: 10000 }, (_, i) => [
    '+55119' + (80000000 + i),
    'Cliente ' + i,
    '12h',
    'Happy Day',
  ]);
  const csv = [header, ...rows].map(row => row.join(';')).join('\n');
  it('keeps numbered CSV fields identical to Excel through the last row', () => {
    const result = parseContactFile(csv);
    expect(result).toEqual(excelContacts([header, ...rows]));
    expect(result.entries).toHaveLength(10000);
    expect(result.entries[9999].excel_variables).toEqual({
      v1: 'Cliente 9999',
      v2: '12h',
      v3: 'Happy Day',
    });
    expect(() => parseContactFile(csv + '\n' + rows[0].join(';'))).toThrow(
      'contact_limit'
    );
    expect(() => excelContacts([header, ...rows, rows[0]])).toThrow(
      'contact_limit'
    );
  });
  it('reports duplicates and missing variables', () => {
    const result = parseContactFile(
      '\uFEFFTelefone;{{1}};{{2}}\n11999990001;"Ana; Maria";20h\n11999990001;Ana;20h\n11999990002;Bia;'
    );
    expect(result.skipped).toEqual([3, 4]);
    expect(result.entries[0].name).toBe('Ana; Maria');
  });
  it('tracks acknowledged chunks and stops on failure', async () => {
    const progress = { value: null };
    const entries = parseContactFile(csv).entries;
    const createSanitizedList = vi.fn(async ({ batch, entries: part }) => {
      expect(progress.value.done).toBe(batch.offset);
      expect(part).toHaveLength(500);
      return {
        data:
          batch.offset === 9500 ? { id: 42 } : { received: batch.offset + 500 },
      };
    });
    const run = () =>
      importContacts(
        { createSanitizedList },
        { name: 'test', entries },
        progress
      );
    expect((await run()).data.id).toBe(42);
    expect(createSanitizedList).toHaveBeenCalledTimes(20);
    createSanitizedList
      .mockClear()
      .mockResolvedValueOnce({ data: { received: 500 } })
      .mockRejectedValueOnce(Error('offline'));
    await expect(run()).rejects.toThrow('offline');
    expect(createSanitizedList).toHaveBeenCalledTimes(2);
    expect(progress.value).toBeNull();
    await run();
    expect(createSanitizedList.mock.calls[2][0].batch).toEqual(
      createSanitizedList.mock.calls[1][0].batch
    );
  });
});
