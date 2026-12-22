import { checkContactLimit } from './excelContacts';

const pending = new WeakMap();

function session(entries, name) {
  const previous = pending.get(entries);
  if (previous?.name === name && previous.expires > Date.now()) return previous;
  const state = {
    id: crypto.randomUUID(),
    name,
    offset: 0,
    expires: Date.now() + 14 * 60 * 1000,
  };
  pending.set(entries, state);
  return state;
}

export async function importContacts(api, payload, progress) {
  const { name, entries } = payload;
  const total = entries.length;
  checkContactLimit(total);
  const size = 500;
  progress.value = { done: 0, total };
  try {
    if (total <= size) return await api.createSanitizedList(payload);
    const upload = session(entries, name);
    const send = async offset => {
      progress.value = { done: offset, total };
      const result = await api.createSanitizedList({
        name,
        entries: entries.slice(offset, offset + size),
        batch: { id: upload.id, offset, total },
      });
      const done = Math.min(offset + size, total);
      if (done === total) {
        if (!result.data?.id) throw Error('incomplete');
        pending.delete(entries);
        return result;
      }
      if (result.data?.received !== done) throw Error('incomplete');
      upload.offset = done;
      return send(done);
    };
    return await send(upload.offset);
  } catch (error) {
    if (error.response?.status === 422) pending.delete(entries);
    throw error;
  } finally {
    progress.value = null;
  }
}
