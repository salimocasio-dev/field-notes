import { Component, useEffect, useState, type ComponentType, type ReactNode } from 'react';

import type { ShellRoute } from '../nav/routes.ts';
import { LoadFailed, PartLoading } from '../shell/states.tsx';
import type { AppModule, ModuleContext, ModuleScreenProps } from './types.ts';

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
  context,
  route,
  onRetry,
  onHome,
}: FallbackProps & {
  readonly module: AppModule;
  readonly context: ModuleContext;
  readonly route: ShellRoute;
}) {
  const [loaded, setLoaded] = useState<Loaded>({ phase: 'loading' });
  useEffect(() => {
    let gone = false;
    module.load(context).then(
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
  }, [module, context]);

  if (loaded.phase === 'loading') return <PartLoading />;
  if (loaded.phase === 'failed') return <LoadFailed onRetry={onRetry} onHome={onHome} />;
  return <loaded.Screen route={route} />;
}

/**
 * Shows one part. It is keyed by the part's id, so that going from one address of a part to
 * another keeps it; a new run remounts the whole shell, and with it every part.
 */
export function ModuleHost({
  module,
  context,
  route,
  onHome,
}: {
  readonly module: AppModule;
  readonly context: ModuleContext;
  readonly route: ShellRoute;
  readonly onHome: () => void;
}) {
  const [attempt, setAttempt] = useState(0);
  const retry = () => {
    setAttempt(attempt + 1);
  };
  const key = `${module.id}:${String(attempt)}`;
  return (
    <PartBoundary key={key} onRetry={retry} onHome={onHome}>
      <Part
        key={key}
        module={module}
        context={context}
        route={route}
        onRetry={retry}
        onHome={onHome}
      />
    </PartBoundary>
  );
}
