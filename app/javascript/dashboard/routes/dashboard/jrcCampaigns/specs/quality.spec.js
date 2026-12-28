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
  it.each([{ error: true }, { at: 1 }])(
    'does not display a healthy state for %o',
    async overrides => {
      const wrapper = await open(overrides);
      expect(wrapper.text()).not.toContain('Saudável');
      expect(wrapper.text()).toContain('Desconhecido');
    }
  );
});
