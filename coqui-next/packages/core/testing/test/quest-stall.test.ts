import * as navcat from 'navcat';
import { expect, it, vi } from 'vitest';
import { createQuestHarness } from '../src/index.ts';
import { fixture, point } from './quest-fixture.ts';

vi.mock('navcat', { spy: true });

it('fails immediately if moveAlongSurface makes zero movement', () => {
  const session = createQuestHarness(fixture()).createSession();
  const move = vi.mocked(navcat.moveAlongSurface).mockClear().mockImplementationOnce((_mesh, nodeRef, position) =>
    ({ success: true, nodeRef, position, visited: [nodeRef] }));
  try {
    expect(() => { session.walkTo(point(10, 4), 'key'); }).toThrow(/get-key: key: navcat movement stalled/u);
    expect(move).toHaveBeenCalledTimes(1);
    expect(session.movementTicks).toBe(0);
    expect(session.nowMs).toBe(1_000);
  } finally {
    move.mockRestore();
  }
});
