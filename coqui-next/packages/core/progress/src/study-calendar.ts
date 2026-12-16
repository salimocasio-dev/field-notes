import type { CalendarDate, LocalDayKey } from '@coqui/contracts';

export const DAY_MS = 864e5;
const MINUTE_MS = 60_000;

/** Construct from civil fields, including years 0–99 and day overflow. */
export function civilTime(
  day: CalendarDate,
  utc: boolean,
  hour = 0,
  minute = 0,
  second = 0,
  ms = 0,
): number {
  // Seed with the correct wall time before changing the date, so a midnight
  // transition cannot move the requested hour.
  const date = new Date(
    utc
      ? Date.UTC(2000, 0, 1, hour, minute, second, ms)
      : new Date(2000, 0, 1, hour, minute, second, ms).getTime(),
  );
  return utc
    ? date.setUTCFullYear(day.year, day.month - 1, day.day + date.getUTCDate() - 1)
    : date.setFullYear(day.year, day.month - 1, day.day + date.getDate() - 1);
}

/** Projects instants into the device calendar or an explicit fixed offset in minutes. */
export class StudyCalendar {
  constructor(readonly utcOffset: number | null = null) {}

  dateAt(instantMs: number): CalendarDate {
    const offset = this.utcOffset;
    const date = new Date(instantMs + (offset ?? 0) * MINUTE_MS);
    if (!Number.isFinite(date.getTime())) throw new RangeError('Invalid study instant.');
    return offset === null
      ? { year: date.getFullYear(), month: date.getMonth() + 1, day: date.getDate() }
      : { year: date.getUTCFullYear(), month: date.getUTCMonth() + 1, day: date.getUTCDate() };
  }

  dayKey(instantMs: number): LocalDayKey {
    return civilDayKey(this.dateAt(instantMs));
  }

  nextMorning(instantMs: number): number {
    const date = this.dateAt(instantMs);
    return (
      civilTime({ ...date, day: date.day + 1 }, this.utcOffset !== null, 4) -
      (this.utcOffset ?? 0) * MINUTE_MS
    );
  }
}

export function civilDayKey(day: CalendarDate): LocalDayKey {
  return `${String(day.year).padStart(4, '0')}-${String(day.month).padStart(2, '0')}-${String(day.day).padStart(2, '0')}`;
}

const utcCalendar = new StudyCalendar(0);

export function shiftCivilDay(day: CalendarDate, days: number): CalendarDate {
  return utcCalendar.dateAt(civilTime({ ...day, day: day.day + days }, true));
}

/** Count consecutive active dates, including a streak still alive from yesterday. */
export function countStreak(
  activity: Readonly<Record<string, unknown>>,
  today: CalendarDate,
  includeYesterday = true,
): number {
  let day = today;
  const active = (date: CalendarDate) => {
    const key = civilDayKey(date);
    return Object.hasOwn(activity, key) && Boolean(activity[key]);
  };
  if (includeYesterday && !active(day)) day = shiftCivilDay(day, -1);
  let count = 0;
  while (active(day)) {
    count++;
    day = shiftCivilDay(day, -1);
  }
  return count;
}
