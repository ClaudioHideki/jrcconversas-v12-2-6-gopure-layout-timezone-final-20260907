import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import JrcCampaignsPage from '../JrcCampaignsPage.vue';
import api from 'dashboard/api/jrcCampaigns';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/jrcCampaigns', () => ({
  default: {
    get: vi.fn(),
    metadata: vi.fn(),
    analytics: vi.fn(),
    requestReview: vi.fn(),
    approve: vi.fn(),
    launch: vi.fn(),
    delete: vi.fn(),
  },
}));
enableAutoUnmount(afterEach);
const Wizard = {
  name: 'CampaignWizard',
  props: ['campaign', 'initialSanitizedListId'],
  emits: ['reviewRequested'],
  template: '<div data-wizard />',
};
const Lists = {
  name: 'SanitizedLists',
  emits: ['useList'],
  template: '<div data-lists />',
};
const campaign = {
  id: 17,
  name: 'QA campaign',
  status: 'draft',
  approval_valid: false,
  estimated_recipients: 1,
  created_at: new Date().toISOString(),
  delivery_channel: 'whatsapp',
  delay_min_seconds: 60,
  delay_max_seconds: 60,
  sending_window: { days: [1], start: '08:00', end: '18:00' },
  campaign_inboxes: [],
  steps: [],
  review_digest: 'synthetic-digest',
  review_snapshot: {
    recipients: [{ name: 'QA', destination: '+5511999999000' }],
    configuration: {},
  },
};
const global = {
  stubs: {
    CampaignWizard: Wizard,
    SanitizedLists: Lists,
    CampaignPerformanceChart: true,
    VDropdown: { template: '<div><slot /><slot name="popper" /></div>' },
  },
  mocks: { $t: key => key },
};

describe('campaign page preserves the saved draft through review and launch', () => {
  afterEach(() => vi.restoreAllMocks());

  beforeEach(() => {
    vi.clearAllMocks();
    api.get.mockResolvedValue({ data: [] });
    api.metadata.mockResolvedValue({
      data: {
        labels: [],
        source_inboxes: [],
        whatsapp_inboxes: [],
        email_inboxes: [],
        pipelines: [],
        sanitized_lists: [],
      },
    });
    api.analytics.mockResolvedValue({
      data: {
        summary: {},
        previous_summary: {},
        series: [],
        failure_reasons: [],
      },
    });
    api.requestReview.mockResolvedValue({ data: campaign });
    api.approve.mockResolvedValue({
      data: { ...campaign, approval_valid: true },
    });
    api.launch.mockResolvedValue({ data: { ...campaign, status: 'running' } });
  });

  it('opens on dispatches, omits consent registration and groups recipient history under reports', async () => {
    const wrapper = mount(JrcCampaignsPage, { global });
    await flushPromises();
    expect(wrapper.vm.activeTab).toBe('dispatches');
    expect(wrapper.vm.tabs.map(tab => tab.key)).toEqual([
      'dispatches',
      'sequences',
      'sanitize',
      'blacklist',
      'reports',
      'health',
    ]);
    expect(wrapper.text()).not.toContain('JRC_CAMPAIGNS.GOVERNANCE.CONSENTS');
    await wrapper
      .findAll('button')
      .find(button => button.text() === 'JRC_CAMPAIGNS.TABS.REPORTS')
      .trigger('click');
    expect(wrapper.text()).toContain('JRC_CAMPAIGNS.REPORT_LAYOUT.RESULTS');
    await wrapper
      .findAll('button')
      .find(button => button.text() === 'JRC_CAMPAIGNS.REPORT_AUDIENCE.TITLE')
      .trigger('click');
    expect(wrapper.text()).toContain('JRC_CAMPAIGNS.REPORT_AUDIENCE.CAMPAIGN');
    expect(wrapper.text()).not.toContain('JRC_CAMPAIGNS.REPORT_LAYOUT.RESULTS');
    await wrapper
      .findAll('button')
      .find(
        button => button.text() === 'JRC_CAMPAIGNS.REPORT_LAYOUT.PERFORMANCE'
      )
      .trigger('click');
    expect(wrapper.text()).toContain('JRC_CAMPAIGNS.REPORT_LAYOUT.RESULTS');
  });

  it('opens review for the same saved ID and sends a launch request only after approval and a separate Start click', async () => {
    const wrapper = mount(JrcCampaignsPage, { global });
    await flushPromises();
    expect(wrapper.text()).not.toMatch(/JARVIS|JEV/);
    const create = wrapper
      .findAll('button')
      .find(button => button.text() === 'JRC_CAMPAIGNS.NEW_CAMPAIGN');
    await create.trigger('click');
    wrapper.getComponent(Wizard).vm.$emit('reviewRequested', campaign);
    await flushPromises();
    expect(wrapper.find('[data-wizard]').exists()).toBe(false);
    expect(api.requestReview).toHaveBeenCalledExactlyOnceWith(17);
    expect(api.launch).not.toHaveBeenCalled();
    const dialog = wrapper.get('[role="dialog"]');
    await dialog.get('input[type="checkbox"]').setValue(true);
    api.get.mockResolvedValue({
      data: [{ ...campaign, approval_valid: true }],
    });
    await dialog
      .findAll('button')
      .find(button => button.text() === 'JRC_CAMPAIGNS.GOVERNANCE.APPROVE')
      .trigger('click');
    await flushPromises();
    expect(api.approve).toHaveBeenCalledExactlyOnceWith(17, 'synthetic-digest');
    expect(api.launch).not.toHaveBeenCalled();
    expect(wrapper.find('[role="dialog"]').exists()).toBe(false);
    await wrapper.get('button[title="JRC_CAMPAIGNS.START"]').trigger('click');
    await flushPromises();
    expect(api.launch).toHaveBeenCalledExactlyOnceWith(17);
  });

  it('exposes confirmed deletion in the campaign actions and refreshes the list', async () => {
    api.get.mockResolvedValueOnce({
      data: [{ ...campaign, status: 'completed' }],
    });
    api.delete.mockResolvedValue({});
    const confirm = vi.spyOn(window, 'confirm').mockReturnValue(false);
    const wrapper = mount(JrcCampaignsPage, { global });
    await flushPromises();
    const remove = wrapper.get(
      'button[aria-label="JRC_CAMPAIGNS.DELETE_NAMED"]'
    );
    expect(remove.element.closest('tr').textContent).toContain(campaign.name);
    await remove.trigger('click');
    expect(api.delete).not.toHaveBeenCalled();
    confirm.mockReturnValue(true);
    await remove.trigger('click');
    await flushPromises();
    expect(api.delete).toHaveBeenCalledExactlyOnceWith(17);
    expect(wrapper.text()).not.toContain(campaign.name);
  });

  it.each(['running', 'paused'])(
    'disables deletion for a %s campaign',
    async status => {
      api.get.mockResolvedValue({ data: [{ ...campaign, status }] });
      const wrapper = mount(JrcCampaignsPage, { global });
      await flushPromises();
      expect(
        wrapper.get('button[aria-label="JRC_CAMPAIGNS.DELETE_NAMED"]').element
          .disabled
      ).toBe(true);
      expect(api.delete).not.toHaveBeenCalled();
    }
  );

  it('opens a new campaign with the selected sanitized list instead of treating it as an existing campaign', async () => {
    const wrapper = mount(JrcCampaignsPage, { global });
    await flushPromises();
    await wrapper
      .findAll('button')
      .find(button => button.text() === 'JRC_CAMPAIGNS.TABS.SANITIZE')
      .trigger('click');
    wrapper.getComponent(Lists).vm.$emit('useList', { id: 7 });
    await flushPromises();
    expect(wrapper.getComponent(Wizard).props('initialSanitizedListId')).toBe(
      7
    );
    expect(wrapper.getComponent(Wizard).props('campaign')).toBe(null);
    expect(api.requestReview).not.toHaveBeenCalled();
    expect(api.launch).not.toHaveBeenCalled();
  });
});
