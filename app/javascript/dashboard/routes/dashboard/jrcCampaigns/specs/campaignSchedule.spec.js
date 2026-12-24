import { describe, expect, it, vi } from 'vitest';
import { mount } from '@vue/test-utils';
import CampaignActions from '../components/CampaignActions.vue';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: (key, args) => args?.date || key }),
}));

describe('campaign schedule menu', () => {
  it('shows the scheduled time in the campaign zone and preserves manual launch', async () => {
    const campaign = {
      name: 'Teste',
      status: 'draft',
      trigger_type: 'scheduled',
      scheduled_at: '2026-12-27T22:00:00Z',
      sending_window: { timezone: 'America/Sao_Paulo' },
    };
    const wrapper = mount(CampaignActions, {
      props: { campaign },
      global: {
        stubs: {
          VDropdown: { template: '<div><slot name="popper" /></div>' },
        },
      },
    });
    expect(wrapper.text()).toContain('27/12/2026');
    expect(wrapper.text()).toContain('19:00');
    expect(wrapper.emitted('launch')).toBeUndefined();
    await wrapper.setProps({
      campaign: { ...campaign, trigger_type: 'manual' },
    });
    expect(wrapper.text()).toContain('JRC_CAMPAIGNS.START');
    wrapper.unmount();
  });
});
