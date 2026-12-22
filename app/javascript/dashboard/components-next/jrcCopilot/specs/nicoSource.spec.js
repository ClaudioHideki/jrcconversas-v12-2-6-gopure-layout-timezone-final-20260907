import { describe, expect, it } from 'vitest';
import { extractSource } from '../nicoSource';

function source(name, text) {
  const bytes = new TextEncoder().encode(text);
  return { name, size: bytes.length, arrayBuffer: async () => bytes.buffer };
}

describe('NICO knowledge import', () => {
  it.each(['txt', 'CSV'])('reads UTF-8 %s without changing URLs', async ext => {
    const text = 'Oferta;https://example.org/?gp2=1&horário=12#item';
    expect(await extractSource(source('Fonte.' + ext, text))).toBe(text);
  });

  it.each([
    ['file.pdf.exe', 'test'],
    ['empty.txt', '   '],
    ['binary.txt', 'a\0b'],
    ['long.txt', 'a'.repeat(20001)],
  ])(
    'rejects invalid source %s instead of truncating it',
    async (name, text) => {
      await expect(extractSource(source(name, text))).rejects.toThrow();
    }
  );

  it('rejects oversized files before reading the contents', async () => {
    await expect(extractSource({ size: 5242881 })).rejects.toThrow('size');
  });
});
