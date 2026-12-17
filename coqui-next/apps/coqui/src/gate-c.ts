import { runGateCTorture, type AudioCoordinator } from '@coqui/platform';

// The Gate C torture run, for a developer build on a real phone. `main.tsx` calls it only in
// development, so a release has no trace of it.
export function installGateC(
  target: Pick<Window, 'coquiGateC'>,
  audio: () => AudioCoordinator | null,
): void {
  target.coquiGateC = async (clipId, locale = 'es-US') => {
    const coordinator = audio();
    if (coordinator === null) throw new Error('the app has not started');
    const report = await runGateCTorture(coordinator, { clipId, locale });
    console.info(JSON.stringify(report, null, 2));
    return report;
  };
}
