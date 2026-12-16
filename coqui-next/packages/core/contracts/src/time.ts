// Contracts never read the host clock or timezone. A Dart DateTime that is an instant
// becomes epoch milliseconds; a local calendar day becomes one of the types below.

/** A local calendar day written `YYYY-MM-DD`. */
export type LocalDayKey = string;

/** A local calendar day as numbers; `month` and `day` start at 1. */
export interface CalendarDate {
  readonly year: number;
  readonly month: number;
  readonly day: number;
}
