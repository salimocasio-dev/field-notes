import type { AppRoute } from '@coqui/contracts';
import { Component, useEffect, useState, type ComponentType, type ReactNode } from 'react';

import { LoadFailed, PartLoading } from '../shell/states.tsx';
import type { AppModule, ModuleScreenProps } from './types.ts';

interface FallbackProps {
  readonly onRetry: () => void;
  readonly onHome: () => void;
}

/** A part that throws shows its own failure: the shell stays. */
class PartBoundary extends Component<
  FallbackProps & { readonly children: ReactNode },
  { readonly failed: boolean }
> {
  override state = { failed: false };

  static getDerivedStateFromError(): { readonly failed: boolean } {
    return { failed: true };
  }

  override componentDidCatch(error: unknown): void {
    console.warn('a part of the app failed', error);
  }

  override render(): ReactNode {
    return this.state.failed ? (
      <LoadFailed onRetry={this.props.onRetry} onHome={this.props.onHome} />
    ) : (
      this.props.children
    );
  }
}

type Loaded =
  | { readonly phase: 'loading' }
  | { readonly phase: 'failed' }
  | { readonly phase: 'ready'; readonly Screen: ComponentType<ModuleScreenProps> };

function Part({
  module,
  route,
  onRetry,
  onHome,
}: FallbackProps & { readonly module: AppModule; readonly route: AppRoute }) {
  const [loaded, setLoaded] = useState<Loaded>({ phase: 'loading' });
  useEffect(() => {
    let gone = false;
    module.load().then(
      ({ Screen }) => {
        if (!gone) setLoaded({ phase: 'ready', Screen });
      },
      (error: unknown) => {
        console.warn(`the ${module.id} part did not load`, error);
        if (!gone) setLoaded({ phase: 'failed' });
      },
    );
    return () => {
      gone = true;
    };
  }, [module]);

  if (loaded.phase === 'loading') return <PartLoading />;
  if (loaded.phase === 'failed') return <LoadFailed onRetry={onRetry} onHome={onHome} />;
  return <loaded.Screen route={route} />;
}

export function ModuleHost({
  module,
  route,
  onHome,
}: {
  readonly module: AppModule;
  readonly route: AppRoute;
  readonly onHome: () => void;
}) {
  const [attempt, setAttempt] = useState(0);
  const retry = () => {
    setAttempt(attempt + 1);
  };
  const key = `${module.id}:${String(attempt)}`;
  return (
    <PartBoundary key={key} onRetry={retry} onHome={onHome}>
      <Part key={key} module={module} route={route} onRetry={retry} onHome={onHome} />
    </PartBoundary>
  );
}
