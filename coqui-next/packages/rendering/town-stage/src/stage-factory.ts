import type { TownStageFactory, TownStageOptions } from '@coqui/contracts';
import { ThreeTownStage } from './stage.ts';
import type { ThreeTownStageFactoryConfig } from './types.ts';

export class ThreeTownStageFactory implements TownStageFactory<HTMLElement> {
  private readonly config: ThreeTownStageFactoryConfig;

  constructor(config: ThreeTownStageFactoryConfig = {}) {
    this.config = config;
  }

  async create(mount: HTMLElement, options: TownStageOptions): Promise<ThreeTownStage> {
    const stage = new ThreeTownStage(mount, options, this.config);
    await stage.initialize();
    return stage;
  }
}

export function createTownStageFactory(
  config: ThreeTownStageFactoryConfig = {},
): ThreeTownStageFactory {
  return new ThreeTownStageFactory(config);
}
