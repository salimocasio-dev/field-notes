import type { ShellNavigator } from './nav/navigator.ts';
import { isHome } from './nav/routes.ts';

/**
 * Android's back goes through the navigator. It answers false at home (and while nothing shows),
 * and the activity then leaves the app.
 */
export function installNativeBack(
  target: Pick<Window, 'coquiNativeBack'>,
  navigator: Pick<ShellNavigator, 'current' | 'back'>,
  ready: () => boolean,
): void {
  target.coquiNativeBack = () => {
    const current = navigator.current;
    if (!ready() || current === null || isHome(current)) return false;
    navigator.back();
    return true;
  };
}
