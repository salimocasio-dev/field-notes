import {
  MOBILE_TOWN_STAGE_QUALITY,
  type TownPack,
  type TownStageFactory,
} from '@coqui/contracts';
import { createDefaultTownStageFactory } from '@coqui/feature-town';
import { prepareActiveTownPack } from '@coqui/town-overlays';
import { buildActiveTownScenes, getTownScene } from '@coqui/town-scenes';
import { createTownStageFactory, type StageSceneDescriptor } from '@coqui/town-stage';

/**
 * The Town's stage for `pack`. With models it is the feature's own factory. Without any, the
 * scenes and the quality are the same, and every model request fails at once: the stage draws
 * plain shapes instead of asking for files this build does not hold.
 */
export function createPackStageFactory(pack: TownPack, models: boolean): TownStageFactory<HTMLElement> {
  if (models) return createDefaultTownStageFactory({ pack });
  const scenes = buildActiveTownScenes(Object.values(prepareActiveTownPack(pack).rooms));
  const sceneResolver = (sceneId: string): StageSceneDescriptor | null =>
    scenes[sceneId] ?? getTownScene(sceneId) ?? null;
  const inner = createTownStageFactory({
    sceneResolver,
    allowFallbackScene: true,
    loadGltf: () => Promise.reject(new Error('no models in this build')),
  });
  return {
    create(mount, options) {
      return inner.create(mount, {
        ...options,
        quality: {
          maxPixelRatio: Math.min(
            options.quality.maxPixelRatio,
            MOBILE_TOWN_STAGE_QUALITY.maxPixelRatio,
          ),
          shadows: MOBILE_TOWN_STAGE_QUALITY.shadows,
          floatEnvironmentMaps: MOBILE_TOWN_STAGE_QUALITY.floatEnvironmentMaps,
        },
      });
    },
  };
}
