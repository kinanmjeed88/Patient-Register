import { ensureProductionBundle } from './helpers/productionBundle';

/** Builds the production bundle once for the whole run (see `bundleLayout.test.tsx`). */
export default async function setup(): Promise<void> {
  await ensureProductionBundle();
}
