import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { createI18n } from 'vue-i18n';
import messages from 'dashboard/i18n/locale/en/jrcCampaigns.json';
import CampaignHealth from '../components/CampaignHealth.vue';
import ReportsPanel from '../components/ReportsPanel.vue';
import api from 'dashboard/api/jrcCampaigns';

vi.mock('dashboard/api/jrcCampaigns', () => ({
  default: { health: vi.fn(), healthActivity: vi.fn(), report: vi.fn() },
}));
enableAutoUnmount(afterEach);

const withMessages = () => ({
  plugins: [
    createI18n({ legacy: false, locale: 'en', messages: { en: messages } }),
  ],
});

const open = async overrides => {
  api.healthActivity.mockImplementation(async days => ({
    data: { days, at: 1234567890, activity: { 1: { rows: [] } } },
  }));
  const sample = {
    at: Math.floor(Date.now() / 1000),
    number: 'GREEN',
    templates: { 'sale/pt_BR': 'YELLOW' },
    details: { 'sale/pt_BR': { status: 'PAUSED', category: 'MARKETING' } },
    ...overrides,
  };
  api.health.mockResolvedValue({
    data: {
      settings: { monitor: true },
      alerts: [['WhatsApp', 'now', 'test']],
      catalog: {
        1: {
          number: { color: 'GREEN', status: 'CONNECTED' },
          models: { sale: { color: 'YELLOW', status: 'PAUSED' } },
        },
      },
      samples: { 1: [sample] },
      inboxes: { 1: 'Synthetic' },
    },
  });
  const wrapper = mount(CampaignHealth, { global: withMessages() });
  await flushPromises();
  await wrapper
    .findAll('nav button')
    .find(b => b.text() === 'Histórico')
    .trigger('click');
  return wrapper;
};

describe('WhatsApp health', () => {
  it('distinguishes the official status from template and phone ratings', async () => {
    const wrapper = await open({});
    expect(wrapper.findAll('nav button').map(button => button.text())).toEqual([
      'Visão geral',
      'Números',
      'Templates',
      'Histórico',
      'Configurações',
    ]);
    expect(wrapper.text()).toContain('Histórico de qualidade');
    expect(wrapper.text()).toContain('Saudável');
    expect(wrapper.text()).toContain('Atenção');
    expect(wrapper.text()).toContain('Pausado');
    expect(wrapper.text()).toContain('Marketing');
    expect(wrapper.emitted('update')[0][0]).toMatchObject({
      indicator: '🔴',
      alerts: 1,
    });
  });
  it('refreshes after 15 seconds and draws only recorded points within the selected period', async () => {
    vi.useFakeTimers();
    try {
      const wrapper = await open({});
      const now = Math.floor(Date.now() / 1000);
      const history = [0, 10, 20, 35].map(days => ({
        at: now - days * 86400,
        number: 'YELLOW',
        templates: {},
      }));
      api.health.mockResolvedValue({
        data: {
          settings: { monitor: true },
          inboxes: { 1: 'Synthetic' },
          samples: { 1: history },
          catalog: {
            1: { number: { color: 'YELLOW', status: 'CONNECTED' }, models: {} },
          },
        },
      });
      await vi.advanceTimersByTimeAsync(15000);
      expect(wrapper.emitted('update').at(-1)[0].indicator).toBe('🟡');
      const points = () => wrapper.findAll('button[title]');
      expect(points()).toHaveLength(1);
      const verifyPeriod = async (n, count) => {
        await wrapper
          .findAll('button')
          .find(b => b.text() === n + ' dias')
          .trigger('click');
        expect(points()).toHaveLength(count);
      };
      await verifyPeriod(15, 2);
      await verifyPeriod(30, 3);
      await verifyPeriod(7, 1);
    } finally {
      vi.useRealTimers();
    }
  });
  it.each([{ error: true }, { at: 1 }])(
    'does not display a healthy state for %o',
    async overrides => {
      const wrapper = await open(overrides);
      expect(wrapper.text()).not.toContain('Saudável');
      expect(wrapper.text()).toContain('Desconhecido');
    }
  );
});

const click = (wrapper, label) =>
  wrapper
    .findAll('button')
    .find(b => b.text() === label)
    .trigger('click');
it('separates phone and template quality and confirms before saving', async () => {
  const wrapper = await open({});
  await click(wrapper, 'Números');
  expect(wrapper.text()).toContain('Conectado');
  expect(wrapper.text()).not.toContain('sale');
  await click(wrapper, 'Templates');
  expect(wrapper.text()).toContain('Pausado');
  expect(wrapper.text()).not.toContain('Conectado');
  api.health.mockClear();
  await click(wrapper, 'Ativar proteção recomendada');
  await click(wrapper, 'Cancelar');
  expect(api.health).not.toHaveBeenCalled();
  await click(wrapper, 'Ativar proteção recomendada');
  await click(wrapper, 'Confirmar ativação');
  expect(api.health).toHaveBeenCalledWith(
    'save',
    expect.objectContaining({
      monitor: true,
      internal_guard: true,
      adaptive: true,
      progressive: true,
      frequency: 1,
      weekly: 3,
      monthly: 8,
      batch: 150,
      initial: 50,
      interval: 10,
      failure_percent: 10,
      pause: ['RED'],
    })
  );
});
it('loads only the selected WhatsApp report and separates blocks from restrictions', async () => {
  const wrapper = mount(ReportsPanel, {
    global: withMessages(),
    props: {
      campaigns: [
        { id: 7, name: 'Oferta', delivery_channel: 'whatsapp' },
        { id: 8, name: 'Outra', delivery_channel: 'email' },
      ],
    },
  });
  api.report.mockResolvedValue({
    data: {
      pagination: { page: 1, pages: 1, total: 3 },
      recipients: [
        { id: 1, phone_number: '1', status: 'failed', error_code: '131050' },
        { id: 2, phone_number: '2', status: 'sent' },
        { id: 3, phone_number: '3', status: 'delivered' },
      ],
      insights: {
        rows: [
          { phone: '1', blocked: true },
          { phone: '2', recent_streak: 2 },
          { phone: '3', refused: true, delivered: 5, read: 3, replied: 1 },
        ],
      },
    },
  });
  await click(wrapper, 'Destinatários');
  expect(api.report).not.toHaveBeenCalled();
  expect(wrapper.text()).not.toContain('Outra');
  await wrapper.get('select').setValue('7');
  await flushPromises();
  expect(api.report).toHaveBeenCalledWith(7, {
    page: 1,
    per_page: 25,
    audience_health: '1',
  });
  expect(wrapper.text()).toContain('Bloqueado');
  expect(wrapper.text()).toContain('Código 131050');
  expect(wrapper.text()).toContain('Restrições recentes · 2');
  expect(wrapper.text()).toContain('Histórico de recusa');
  expect(wrapper.text()).toContain('5 / 3 / 1');
  await wrapper.get('select').setValue('');
  expect(wrapper.find('table').exists()).toBe(false);
  expect(api.report).toHaveBeenCalledTimes(1);
});

it('keeps the assessment specific to the selected snapshot and template', async () => {
  const wrapper = await open({
    templates: { 'sale/pt_BR': 'UNKNOWN', 'other/pt_BR': 'GREEN' },
    activity: {
      active: [],
      rows: [
        {
          campaign: 1,
          template: 'sale/pt_BR',
          sent: 5,
          failed: 1,
          errors: { 131049: 1 },
        },
        {
          campaign: 1,
          template: 'other/pt_BR',
          sent: 3,
          failed: 1,
          errors: { 131050: 1 },
        },
      ],
    },
  });
  expect(wrapper.text()).toContain('🔴 Revisão prioritária');
  expect(wrapper.text()).toContain('Revisar recusas');
  await click(wrapper, 'sale/pt_BR');
  const reports = wrapper.findAllComponents({ name: 'HealthAssessment' });
  expect(reports).toHaveLength(2);
  expect(reports[1].text()).toContain('Revisar restrições');
  expect(reports[1].text()).not.toContain('Revisar recusas');
  expect(wrapper.text()).toContain('Sem classificação');
  expect(wrapper.findAll('button[title]')).toHaveLength(2);
  expect(wrapper.emitted('update')[0][0].indicator).toBe('🔴');
});
it('keeps missing activity separate from an empty observation', async () => {
  const wrapper = await open({});
  expect(wrapper.text()).toContain('Sem dados de atividade');
  expect(wrapper.text()).not.toContain('Sem envios em 24 h');
});

it('assesses historical activity without a Meta rating and ignores outdated requests', async () => {
  const wrapper = await open({});
  api.health.mockResolvedValue({
    data: {
      settings: { monitor: true },
      alerts: [],
      inboxes: { 1: 'Synthetic' },
      samples: {},
      catalog: {
        1: {
          fresh: true,
          number: { color: 'RED' },
          models: {
            'sale/pt_BR': {
              color: 'UNKNOWN',
              status: 'APPROVED',
              availability: 'Piloto limitado',
            },
          },
        },
      },
    },
  });
  await click(wrapper, 'Consultar Meta agora');
  await flushPromises();
  const result = days => ({
    data: {
      days,
      at: 1234567890,
      activity: {
        1: {
          rows: [
            {
              template: 'sale/pt_BR',
              sent: 10,
              delivered: 5,
              read: 2,
              failed: 1,
              errors: { 131049: 1 },
            },
          ],
        },
      },
    },
  });
  api.healthActivity.mockResolvedValueOnce(result(7));
  await click(wrapper, 'Templates');
  await flushPromises();
  expect(wrapper.text()).toContain('Sem classificação');
  expect(wrapper.text()).toContain('Revisar restrições');
  expect(wrapper.text()).toContain('🟡 Atenção');
  expect(wrapper.text()).toContain('50% dos envios');
  let resolve;
  api.healthActivity.mockImplementationOnce(
    () =>
      new Promise(done => {
        resolve = done;
      })
  );
  const period = wrapper.get('select[aria-label="Período da avaliação JRC"]');
  await period.setValue('15');
  await period.setValue('30');
  resolve(result(15));
  await flushPromises();
  expect(wrapper.text()).toContain('⚪ Sem avaliação');
  expect(wrapper.text()).toContain('Sem envios em 30 dias');
  expect(wrapper.text()).toContain('Piloto limitado');
  await period.setValue('1');
  expect(wrapper.text()).toContain('Sem dados de atividade');
});

it('shows the configured stop even without historical sends', async () => {
  const wrapper = await open({});
  api.health.mockResolvedValue({
    data: {
      settings: { monitor: true, internal_guard: true, pause: ['UNKNOWN'] },
      alerts: [],
      inboxes: { 1: 'Synthetic' },
      samples: {},
      catalog: {
        1: {
          fresh: true,
          number: { color: 'GREEN' },
          models: {
            'sale/pt_BR': {
              color: 'UNKNOWN',
              status: 'APPROVED',
              internal_signal: 'YELLOW',
              availability: 'Proteção de qualidade WhatsApp: UNKNOWN',
            },
          },
        },
      },
    },
  });
  await click(wrapper, 'Consultar Meta agora');
  await flushPromises();
  await click(wrapper, 'Templates');
  await flushPromises();
  expect(wrapper.text()).toContain('⚪ Sem avaliação');
  expect(wrapper.text()).toContain('Ritmo reduzido se o envio for permitido');
  expect(wrapper.text()).toContain('Envio bloqueado pela configuração');
});
