import type { AppRoute } from '@coqui/contracts';
import type { ComponentType } from 'react';
import { CallScreen } from './call-screen.tsx';
import { HablarTab } from './hablar-tab.tsx';
import { SpeakingProvider, useSpeakingOptions, type SpeakingOptions } from './speaking-context.tsx';
import { VoiceTestScreen } from './voice-test-screen.tsx';

export interface SpeakingModuleScreenProps {
  readonly route: AppRoute;
}

/** AppModule-compatible descriptor returned by `createSpeakingModule`. */
export interface SpeakingAppModule {
  readonly id: 'speak';
  owns(route: AppRoute): boolean;
  load(): Promise<{ readonly Screen: ComponentType<SpeakingModuleScreenProps> }>;
  readonly chrome?: 'tabBar' | 'full';
}

function SpeakingRouteView({ route }: SpeakingModuleScreenProps) {
  const options = useSpeakingOptions();

  if (route.type === 'tabRoute' && route.tab === 'speak') {
    return <HablarTab />;
  }
  if (route.type === 'callRoute') {
    return <CallScreen placeId={route.placeId} callId={route.callId} />;
  }
  if (route.type === 'voiceTestRoute' && options.voiceTest !== undefined) {
    return <VoiceTestScreen content={options.voiceTest} />;
  }
  return null;
}

/**
 * Route dispatcher for `@coqui/feature-speaking` (`tabRoute('speak')`, `callRoute`, `voiceTestRoute`).
 */
export function SpeakingScreen({ route }: SpeakingModuleScreenProps) {
  return <SpeakingRouteView route={route} />;
}

/**
 * Creates an `AppModule`-compatible descriptor for `@coqui/feature-speaking` (`module.dart`).
 */
export function createSpeakingModule(options: SpeakingOptions = {}): SpeakingAppModule {
  return {
    id: 'speak',
    owns(route: AppRoute): boolean {
      if (route.type === 'tabRoute' && route.tab === 'speak') return true;
      if (route.type === 'callRoute') return true;
      if (route.type === 'voiceTestRoute') return options.voiceTest !== undefined;
      return false;
    },
    load(): Promise<{ readonly Screen: ComponentType<SpeakingModuleScreenProps> }> {
      return Promise.resolve({
        Screen: function BoundSpeakingScreen({ route }: SpeakingModuleScreenProps) {
          return (
            <SpeakingProvider options={options}>
              <SpeakingScreen route={route} />
            </SpeakingProvider>
          );
        },
      });
    },
  };
}
