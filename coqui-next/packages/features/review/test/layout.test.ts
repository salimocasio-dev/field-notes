import { describe, expect, it } from 'vitest';
import { endSchedule } from '../src/end-view';
import { pictureChoiceWidth, whereChoiceCount } from '../src/layout';

describe('the picture arithmetic', () => {
  const base = { gap: 12, aspect: 1 } as const;

  it('stacks pictures: each gets the height left, shared out, at most the width', () => {
    expect(pictureChoiceWidth({ ...base, count: 2, width: 358, height: 400 })).toBe(194);
    expect(pictureChoiceWidth({ ...base, count: 2, width: 150, height: 400 })).toBe(150);
  });

  it('puts them side by side: the width is shared out and the height is not', () => {
    expect(pictureChoiceWidth({ ...base, count: 2, width: 760, height: 400, sideBySide: true })).toBe(374);
    expect(pictureChoiceWidth({ ...base, count: 2, width: 760, height: 300, sideBySide: true })).toBe(300);
  });

  it('keeps 48 px to touch when there is no room, and never goes below zero', () => {
    expect(pictureChoiceWidth({ ...base, count: 3, width: 358, height: 20 })).toBe(48);
    expect(pictureChoiceWidth({ ...base, count: 2, width: 0, height: 20 })).toBe(0);
  });

  it('takes three Where pictures when each is 150 px wide, else two', () => {
    expect(whereChoiceCount({ width: 358, height: 3 * 216 + 24 })).toBe(3);
    expect(whereChoiceCount({ width: 358, height: 400 })).toBe(2);
    expect(whereChoiceCount({ width: 760, height: 160, sideBySide: true })).toBe(2);
    expect(whereChoiceCount({ width: 760, height: 200, sideBySide: true })).toBe(3);
  });
});

describe('the end screen schedule', () => {
  it('arrives in order: Done, the summary, each title, then each word, and last the button', () => {
    const schedule = endSchedule([2, 6]);
    expect(schedule.done).toBe(160);
    expect(schedule.summary).toBe(190);
    expect(schedule.groups[0]).toEqual({ header: 220, rows: [250, 280] });
    // Words stagger one after another, and from the fifth they arrive together.
    expect(schedule.groups[1]?.header).toBe(310);
    expect(schedule.groups[1]?.rows).toEqual([340, 370, 400, 430, 460, 460]);
    expect(schedule.next).toBe(540);
  });
});
