import { defineConfig } from 'vitest/config';
import base from './vitest.quickReplies.config';

export default defineConfig({
  ...base,
  test: {
    ...base.test,
    include: [
      'app/javascript/dashboard/routes/dashboard/serviceDesk/**/*.spec.{js,ts}',
      'app/javascript/dashboard/api/specs/serviceDesk*.spec.js',
      'app/javascript/dashboard/components-next/sidebar/specs/ServiceDeskNavigation.spec.js',
      'app/javascript/dashboard/__tests__/serviceDeskFeatureFlag.spec.js',
      'app/javascript/dashboard/routes/dashboard/jrcCustomers/CompanyEditor.spec.js',
      'app/javascript/portal/requester/*.spec.js',
      'app/javascript/widget/helpers/specs/serviceDeskPortal.spec.js',
      'app/javascript/widget/api/specs/serviceDeskIdentity.spec.js',
      'app/javascript/widget/components/spec/ServiceDeskPortal.spec.js',
      'app/javascript/widget/api/specs/messageAttachments.spec.js',
      'app/javascript/widget/composables/spec/useMessageAttachments.spec.js',
      'app/javascript/widget/components/spec/MessageAttachments.spec.js',
    ],
    pool: 'forks',
    maxWorkers: 1,
    minWorkers: 1,
  },
});
