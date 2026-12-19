import type { AppNavigator, AppRoute } from '@coqui/contracts';

import { addressOf } from './addresses.ts';
import {
  HOME_ROUTE,
  HOME_TAB,
  isHome,
  isTabId,
  MAP_TAB,
  sameRoute,
  tabRoute,
  type ShellRoute,
  type TabRoute,
} from './routes.ts';

// navigator.dart: ShellNavigator. The address is where the app is.
//
// - The Town is home. A part opened from the Town is a new step above it; from part to part the part
//   is switched in place, so back from any part is the Town.
// - `map` means home. A lesson opened from home or a part is a new step; a lesson opened from a
//   lesson takes its place and keeps where the first began.
// - A place, the Videos page or a playlist (a hub) is a step above its part, and a screen opened from
//   it a step above that.
// - The add-word sheet is over Palabras wherever it was opened from.
// - `back` at home does nothing: the phone's own back is the shell's.

/** A screen other screens open over, and come back to. */
export function isHub(route: ShellRoute): boolean {
  return route.type === 'placeRoute' || route.type === 'videosRoute' || route.type === 'playlistRoute';
}

/** Whether `route`, asked for from `below`, is a new step above it. */
export function opensOver(below: ShellRoute, route: ShellRoute): boolean {
  return (
    isHub(below) &&
    (!isHub(route) || (below.type === 'videosRoute' && route.type === 'playlistRoute'))
  );
}

/** What the navigator needs from where the addresses live. */
export interface NavigatorHistory {
  /** A new step in the history, then `arrive`. */
  push(address: string): void;
  /** In place of the step shown now, then `arrive`. */
  replace(address: string): void;
  /** The browser's `history.back()`; null where there is none. */
  readonly back: (() => void) | null;
}

export const BACK_GUARD_MS = 800;

export class ShellNavigator implements AppNavigator {
  /** Whether some module answers a route that is not a tab. */
  answers: (route: ShellRoute) => boolean = () => true;

  private origin_ = HOME_TAB;
  private readonly hubs_: ShellRoute[] = [];
  private current_: ShellRoute | null = null;
  // The address route handled last: the shell asks about one address more than once.
  private arrived: ShellRoute | null = null;
  // The part shown (or under the lesson shown) is a step above home.
  private aboveHome = false;
  // How many history steps sit above the origin.
  private historyDepth = 0;
  // While the browser's back is in flight: where it is going.
  private pending: ShellRoute | null = null;
  // While the add-word sheet shows: the step behind it in the history.
  private behindSheet: ShellRoute | null = null;
  private guard: ReturnType<typeof setTimeout> | null = null;

  constructor(
    private readonly history: NavigatorHistory,
    private readonly later: (action: () => void) => void = (action) => {
      queueMicrotask(action);
    },
  ) {}

  /** Where a lesson returns to: home, or the part it was opened from. */
  get origin(): string {
    return this.origin_;
  }

  /** The hubs under the screen shown, nearest last. */
  get hubs(): readonly ShellRoute[] {
    return [...this.hubs_];
  }

  get current(): ShellRoute | null {
    return this.current_;
  }

  go(route: ShellRoute): void {
    const cur = this.current_;
    if (route.type === 'tabRoute') {
      this.goTab(route, cur);
      return;
    }
    if (!this.answers(route)) {
      console.warn(`No screen registered for route ${addressOf(route)}.`);
      return;
    }
    if (this.hubIndex(route) >= 0) {
      // Going to a hub under the screen is going back to it.
      this.leaveTo(route);
    } else if (cur === null || cur.type === 'tabRoute' || opensOver(cur, route)) {
      this.push(route);
    } else {
      this.replace(route);
    }
  }

  back(): void {
    const cur = this.current_;
    if (cur === null || isHome(cur)) return;
    if (cur.type === 'tabRoute') {
      this.go(HOME_ROUTE);
      return;
    }
    this.leaveTo(this.hubs_.at(-1) ?? tabRoute(this.origin_));
  }

  /**
   * The shell shows the address `route`. Returns the route to show: one no module answers shows
   * what it was opened from, and its address is replaced by that one. Only the first time an address
   * is asked about moves anything.
   */
  arrive(route: ShellRoute): ShellRoute {
    if (!sameRoute(route, this.arrived)) {
      this.arrived = route;
      if (!sameRoute(route, this.current_)) this.take(route);
    } else if (this.pending !== null) {
      this.arriveLeaving(route, this.pending);
    } else if (route.type !== 'tabRoute' && sameRoute(route, this.current_) && !this.answers(route)) {
      this.unanswered(route);
    }
    return this.current_ ?? HOME_ROUTE;
  }

  /** Stops the timer of a back that has not come in yet. */
  dispose(): void {
    this.cancelGuard();
  }

  private goTab(route: TabRoute, cur: ShellRoute | null): void {
    // The bar's centre tab is home.
    const target = route.tab === MAP_TAB ? HOME_ROUTE : route;
    if (target.tab !== HOME_TAB && !isTabId(target.tab)) return;
    if (this.pending !== null) {
      // A back already in flight: it ends on the newest target.
      this.pending = target;
      return;
    }
    if (cur === null) {
      this.replace(target);
    } else if (cur.type === 'tabRoute') {
      if (sameRoute(cur, target)) return;
      if (isHome(cur)) this.push(target);
      else if (isHome(target) && this.history.back !== null && this.aboveHome) {
        this.stepBack(this.history.back, HOME_ROUTE);
      } else this.replace(target);
    } else {
      this.leaveTo(target);
    }
  }

  private take(route: ShellRoute): void {
    if (this.pending !== null) {
      this.arriveLeaving(route, this.pending);
      return;
    }
    const prev = this.current_;
    const behind = this.behindSheet;
    this.behindSheet = null;
    if (prev?.type === 'addWordRoute' && behind !== null && sameRoute(route, behind)) {
      // The browser's own back from the add-word sheet ends on Palabras, as its close does.
      this.arriveLeaving(route, tabRoute('words'));
      return;
    }
    if (route.type === 'tabRoute') {
      this.cancelGuard();
      if (isHome(route)) this.aboveHome = false;
      else if (prev !== null && isHome(prev)) this.aboveHome = true;
      else if (prev === null) this.aboveHome = false;
      this.current_ = route;
      this.clearHubs();
      this.historyDepth = 0;
      this.origin_ = route.tab;
      return;
    }
    if (!this.answers(route)) {
      this.unanswered(route);
      return;
    }
    this.cancelGuard();
    if (isHub(route)) this.takeHub(route, prev);
    else this.takeScreen(route, prev);
    this.current_ = route;
  }

  private takeHub(route: ShellRoute, prev: ShellRoute | null): void {
    if (prev === null) {
      // Opened by its address: a playlist goes back to the Videos page.
      this.origin_ = HOME_TAB;
      this.historyDepth = 0;
      this.clearHubs();
      if (route.type === 'playlistRoute' && this.answers({ type: 'videosRoute' })) {
        this.hubs_.push({ type: 'videosRoute' });
      }
    } else if (prev.type === 'tabRoute') {
      this.origin_ = prev.tab;
      this.clearHubs();
      this.historyDepth = 1;
    } else if (this.hubIndex(route) >= 0) {
      // Back to a hub under the screen.
      const removed = this.hubs_.length - this.hubIndex(route);
      this.hubs_.length = this.hubIndex(route);
      this.historyDepth = Math.max(0, this.historyDepth - removed);
    } else if (opensOver(prev, route)) {
      this.hubs_.push(prev);
      this.historyDepth += 1;
    } else {
      // In place of the screen: only what it opens over stays under it.
      let last = this.hubs_.at(-1);
      while (last !== undefined && !opensOver(last, route)) {
        this.hubs_.pop();
        last = this.hubs_.at(-1);
      }
    }
  }

  private takeScreen(route: ShellRoute, prev: ShellRoute | null): void {
    if (prev === null) {
      this.origin_ = HOME_TAB;
      this.historyDepth = 0;
      this.clearHubs();
      // A playlist's video opened by its address goes back to the playlist.
      if (route.type === 'videoRoute' && route.playlistId !== null) {
        const playlist: AppRoute = { type: 'playlistRoute', playlistId: route.playlistId };
        if (this.answers(playlist)) {
          if (this.answers({ type: 'videosRoute' })) this.hubs_.push({ type: 'videosRoute' });
          this.hubs_.push(playlist);
        }
      }
    } else if (prev.type === 'tabRoute') {
      this.origin_ = prev.tab;
      this.clearHubs();
      this.historyDepth = 1;
    } else if (isHub(prev)) {
      this.hubs_.push(prev);
      this.historyDepth += 1;
    }
    if (route.type === 'addWordRoute') {
      this.behindSheet =
        this.historyDepth > 0 ? (this.hubs_.at(-1) ?? tabRoute(this.origin_)) : null;
      // Over Palabras, whatever opened it.
      this.origin_ = 'words';
      this.clearHubs();
    }
  }

  // An address no screen answers: where it was asked from, in its place.
  private unanswered(route: ShellRoute): void {
    console.warn(`No screen registered for route ${addressOf(route)}.`);
    this.behindSheet = null;
    const prev = this.current_;
    const tab = tabRoute(prev?.type === 'tabRoute' ? prev.tab : this.origin_);
    this.current_ = tab;
    this.origin_ = tab.tab;
    this.clearHubs();
    this.historyDepth = 0;
    if (isHome(tab)) this.aboveHome = false;
    this.later(() => {
      this.replace(tab);
    });
  }

  // The browser's back, on its way to `target`, came in at `route`. The step behind is not always
  // the one the screen was opened from, so whatever it is, the shell ends on `target`.
  private arriveLeaving(route: ShellRoute, target: ShellRoute): void {
    this.behindSheet = null;
    this.cancelGuard();
    this.historyDepth = Math.max(0, this.historyDepth - 1);
    const hubIndex = this.hubIndex(route);
    if (sameRoute(route, target)) {
      this.pending = null;
      this.current_ = route;
      if (route.type === 'tabRoute') {
        this.origin_ = route.tab;
        this.historyDepth = 0;
        if (isHome(route)) this.aboveHome = false;
        this.clearHubs();
      } else if (hubIndex >= 0) {
        this.hubs_.length = hubIndex;
      } else {
        this.clearHubs();
      }
      return;
    }
    const back = this.history.back;
    if (back !== null) {
      // A hub on the way: what is behind it holds the target, so one step more.
      const targetBelow = this.hubIndex(target) >= 0 && this.hubIndex(target) < hubIndex;
      if (
        hubIndex >= 0 &&
        this.historyDepth > 0 &&
        (target.type === 'tabRoute' || targetBelow)
      ) {
        this.hubs_.length = hubIndex;
        this.current_ = route;
        this.stepBack(back, target);
        return;
      }
      // Going home, and the browser shows the part above it: one step more.
      if (isHome(target) && route.type === 'tabRoute' && this.aboveHome) {
        this.aboveHome = false;
        this.current_ = route;
        this.stepBack(back, target);
        return;
      }
    }
    this.pending = null;
    // What stays under the target.
    const targetIndex = this.hubIndex(target);
    if (targetIndex >= 0) this.hubs_.length = targetIndex;
    else this.clearHubs();
    if (target.type === 'tabRoute') {
      this.origin_ = target.tab;
      this.historyDepth = 0;
      this.current_ = target;
      if (isHome(target)) {
        this.aboveHome = false;
      } else if (isHome(route)) {
        // The browser shows the Town: the part goes on top of it, so back from it is the Town.
        this.aboveHome = true;
        this.later(() => {
          this.push(target);
        });
        return;
      }
    } else {
      if (route.type === 'tabRoute') {
        this.origin_ = route.tab;
        this.historyDepth = 0;
      }
      this.current_ = target;
    }
    this.later(() => {
      this.replace(target);
    });
  }

  // Leaves the screen shown for `target`: the browser's back when the screen is a step above where
  // it was opened from, in place of the screen otherwise.
  private leaveTo(target: ShellRoute): void {
    if (this.pending !== null) {
      this.pending = target;
      return;
    }
    if (this.history.back !== null && this.historyDepth > 0) {
      this.stepBack(this.history.back, target);
      return;
    }
    if (target.type === 'tabRoute') {
      this.clearHubs();
      this.historyDepth = 0;
    }
    this.replace(target);
  }

  // Should the browser not answer (nothing behind), the target is shown anyway.
  private stepBack(back: () => void, target: ShellRoute): void {
    this.pending = target;
    const step = this.current_;
    back();
    this.cancelGuard();
    this.guard = setTimeout(() => {
      const to = this.pending;
      if (to === null || !sameRoute(this.current_, step)) return;
      this.pending = null;
      if (to.type === 'tabRoute') {
        this.clearHubs();
        this.historyDepth = 0;
        if (isHome(to)) this.aboveHome = false;
      }
      this.replace(to);
    }, BACK_GUARD_MS);
  }

  private hubIndex(route: ShellRoute): number {
    return this.hubs_.findIndex((hub) => sameRoute(hub, route));
  }

  private clearHubs(): void {
    this.hubs_.length = 0;
  }

  private cancelGuard(): void {
    if (this.guard !== null) clearTimeout(this.guard);
    this.guard = null;
  }

  private push(route: ShellRoute): void {
    this.history.push(addressOf(route));
  }

  private replace(route: ShellRoute): void {
    this.history.replace(addressOf(route));
  }
}
