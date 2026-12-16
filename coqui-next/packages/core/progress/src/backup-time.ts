import { civilTime, DAY_MS } from './study-calendar';

// DateTime.parse accepts short offsets, overflowing fields and basic ISO forms.
const dartDateTime =
  /^([+-]?\d{4,6})-?(\d\d)-?(\d\d)(?:[ T](\d\d)(?::?(\d\d)(?::?(\d\d)(?:[.,](\d+))?)?)?(?: ?([zZ]|([+-])(\d\d)(?::?(\d\d))?))?)?$/;
const timeLimit = 100_000_000 * DAY_MS;
const daysPerGregorianCycle = 146_097;

export function parseBackupMade(value: unknown): number | null {
  if (typeof value !== 'string') return null;
  const parts = dartDateTime.exec(value);
  if (parts === null || parts[0] !== value) return null;
  const year = Number(parts[1]);
  const month = Number(parts[2]);
  const day = Number(parts[3]);
  const hour = Number(parts[4] ?? 0);
  const minute = Number(parts[5] ?? 0);
  const second = Number(parts[6] ?? 0);
  const fraction = (parts[7] ?? '').padEnd(6, '0').slice(0, 6);
  const ms = Number(fraction.slice(0, 3));
  const micros = Number(fraction.slice(3));
  const offsetSign = parts[9] === '-' ? -1 : 1;
  const offset = offsetSign * (Number(parts[10] ?? 0) * 60 + Number(parts[11] ?? 0));
  const isUtc = parts[8] !== undefined;

  let time: number;
  if (isUtc) {
    // Use a safe year in the same Gregorian cycle so an offset can normalize a
    // timestamp back into range before the final time limit check.
    const cycles = Math.floor(year / 400);
    const anchor = civilTime({ year: year - cycles * 400, month, day }, true);
    time =
      anchor +
      (hour * 3600 + (minute - offset) * 60 + second) * 1000 +
      ms +
      cycles * daysPerGregorianCycle * DAY_MS;
  } else {
    // Normalize the date and time as civil fields before projecting through the
    // host's time zone. Out-of-range parts can still carry into valid fields.
    const anchor = new Date(2000, 0, 1, hour, minute, second, ms);
    time = anchor.setFullYear(year, month - 1, day + anchor.getDate() - 1);
  }
  if (!Number.isFinite(time) || Math.abs(time) > timeLimit) return null;
  // Dart validates at microsecond precision before reading the epoch milliseconds.
  return time === timeLimit && micros > 0 ? null : time;
}

/** Local time with second precision and a numeric offset, as written by Flutter. */
export function isoWithOffset(instantMs: number): string {
  const local = new Date(instantMs);
  if (!Number.isFinite(local.getTime())) throw new RangeError('Invalid backup instant.');
  const two = (n: number) => String(n).padStart(2, '0');
  const offset = -local.getTimezoneOffset();
  const minutes = Math.abs(offset);
  const sign = offset < 0 ? '-' : '+';
  return (
    `${String(local.getFullYear()).padStart(4, '0')}-${two(local.getMonth() + 1)}-` +
    `${two(local.getDate())}T${two(local.getHours())}:${two(local.getMinutes())}:${two(local.getSeconds())}` +
    `${sign}${two(Math.trunc(minutes / 60))}:${two(minutes % 60)}`
  );
}
