import './base.css';
import 'floating-vue/dist/style.css';
import { createApp } from 'vue';
import { createI18n } from 'vue-i18n';
import labels from 'dashboard/i18n/locale/en/jrcCampaigns.json';
import Page from 'dashboard/routes/dashboard/jrcCampaigns/JrcCampaignsPage.vue';
let pending = Promise.resolve();
window.axios = Object.fromEntries(
  ['get', 'post', 'patch', 'put', 'delete'].map(method => [
    method,
    (url, arg) => {
      const work = pending.then(() =>
        window.qa([method, url, method === 'get' ? arg?.params : arg])
      );
      pending = work.catch(() => {});
      return work.then(([status, data]) => {
        if (status >= 400) throw { response: { data, status } };
        return { data, status };
      });
    },
  ])
);
createApp(Page)
  .use(createI18n({ legacy: false, locale: 'pt', messages: { pt: labels } }))
  .mount('#app');
