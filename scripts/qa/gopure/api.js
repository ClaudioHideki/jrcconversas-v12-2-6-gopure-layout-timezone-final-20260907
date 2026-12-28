export async function run(op, arg) {
  const [status, data] = await window.qa([op, arg]);
  if (status >= 400) throw { response: { data } };
  return { data };
}
export default {
  requestReview: (id, token) => run('review', token),
  approve: (id, digest) => run('approve', digest),
};
export const useAlert = console.log;
export const useLocale = () => ({ resolvedLocale: 'pt' });
