import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import { afterEach, describe, expect, it, vi } from 'vitest';
import CampaignHealth from '../components/CampaignHealth.vue';
import api from 'dashboard/api/jrcCampaigns';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/api/jrcCampaigns', () => ({ default: { health: vi.fn() } }));
enableAutoUnmount(afterEach);

const open = async overrides => {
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
  const wrapper = mount(CampaignHealth);
  await flushPromises();
  return wrapper;
};

describe('WhatsApp health', () => {
  it('distinguishes the official status from template and phone ratings', async () => {
    const wrapper = await open({});
    expect(wrapper.text()).toContain('Saudável');
    expect(wrapper.text()).toContain('Atenção');
    expect(wrapper.text()).toContain('PAUSED');
    expect(wrapper.text()).toContain('MARKETING');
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
