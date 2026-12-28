import { mount } from '@vue/test-utils';
import { describe, expect, it, vi } from 'vitest';
import AudienceInsights from '../components/AudienceInsights.vue';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: (key, args) => key + JSON.stringify(args) }),
}));

describe('Audience rest simulation', () => {
  const hours = [24, 48, 72, 168, 360];
  it.each(hours)(
    'simulates %i hours without changing selection',
    async value => {
      const index = hours.indexOf(value);
      const report = {
        hours,
        blocked: 9,
        rows: hours.map((period, position) => ({
          phone: String(period),
          rest: hours.slice(position),
        })),
      };
      const original = JSON.stringify(report);
      const wrapper = mount(AudienceInsights, { props: { report } });

      await wrapper.get('select').setValue(String(value));
      expect(wrapper.text()).toContain(
        JSON.stringify({ count: index + 1, total: 5 })
      );
      expect(JSON.stringify(report)).toBe(original);
      expect(wrapper.emitted('changeAudience')).toBeUndefined();
      wrapper.unmount();
    }
  );
});
