// A calendar day with no time or time zone, stored as "yyyy-MM-dd" (the same as Pocket for Mac).
// Money moves on days, so this avoids every midnight / time-zone surprise.
export type Day = string;

export type YearMonth = string; // "yyyy-MM"

const pad = (n: number, w = 2) => String(n).padStart(w, "0");

export function makeDay(year: number, month: number, day: number): Day {
  return `${pad(year, 4)}-${pad(month)}-${pad(day)}`;
}

export function parts(d: Day): [number, number, number] {
  return [Number(d.slice(0, 4)), Number(d.slice(5, 7)), Number(d.slice(8, 10))];
}

export function isDay(s: unknown): s is Day {
  if (typeof s !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(s)) return false;
  const [y, m, d] = parts(s);
  return y >= 1 && m >= 1 && m <= 12 && d >= 1 && d <= daysInMonth(y, m);
}

/** The day `date` falls on in the person's own time zone. */
export function dayOf(date: Date): Day {
  return makeDay(date.getFullYear(), date.getMonth() + 1, date.getDate());
}

export function today(): Day {
  return dayOf(new Date());
}

/** Noon on this day in the person's time zone: safe for display and date pickers. */
export function localDate(d: Day): Date {
  const [y, m, dd] = parts(d);
  return new Date(y, m - 1, dd, 12);
}

const MONTH_DAYS = [0, 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];

function daysInMonth(y: number, m: number): number {
  if (m === 2 && ((y % 4 === 0 && y % 100 !== 0) || y % 400 === 0)) return 29;
  return MONTH_DAYS[m] ?? 0;
}

/** Days since 1970-01-01 (Howard Hinnant's proleptic Gregorian algorithm). */
function epochDay(d: Day): number {
  const [year, month, day] = parts(d);
  const y = month <= 2 ? year - 1 : year;
  const era = Math.floor(y / 400);
  const yoe = y - era * 400;
  const doy = Math.floor((153 * (month + (month > 2 ? -3 : 9)) + 2) / 5) + day - 1;
  const doe = yoe * 365 + Math.floor(yoe / 4) - Math.floor(yoe / 100) + doy;
  return era * 146097 + doe - 719468;
}

function fromEpochDay(z: number): Day {
  const shifted = z + 719468;
  const era = Math.floor(shifted / 146097);
  const doe = shifted - era * 146097;
  const yoe = Math.floor((doe - Math.floor(doe / 1460) + Math.floor(doe / 36524) - Math.floor(doe / 146096)) / 365);
  const y = yoe + era * 400;
  const doy = doe - (365 * yoe + Math.floor(yoe / 4) - Math.floor(yoe / 100));
  const mp = Math.floor((5 * doy + 2) / 153);
  const d = doy - Math.floor((153 * mp + 2) / 5) + 1;
  const m = mp + (mp < 10 ? 3 : -9);
  return makeDay(y + (m <= 2 ? 1 : 0), m, d);
}

export function addDays(d: Day, n: number): Day {
  return n === 0 ? d : fromEpochDay(epochDay(d) + n);
}

/** Month math clamps to the month's end (Jan 31 + 1 month = Feb 28), like Foundation's Calendar. */
export function addMonths(d: Day, n: number): Day {
  if (n === 0) return d;
  const [y, m, dd] = parts(d);
  const total = y * 12 + (m - 1) + n;
  const ny = Math.floor(total / 12);
  const nm = total - ny * 12 + 1;
  return makeDay(ny, nm, Math.min(dd, daysInMonth(ny, nm)));
}

export function addYears(d: Day, n: number): Day {
  return addMonths(d, 12 * n);
}

export function daysBetween(a: Day, b: Day): number {
  return epochDay(b) - epochDay(a);
}

export const yearMonth = (d: Day): YearMonth => d.slice(0, 7);
export const monthContains = (ym: YearMonth, d: Day) => d.startsWith(ym + "-");
export const shiftMonth = (ym: YearMonth, n: number): YearMonth => yearMonth(addMonths(ym + "-01", n));

// ---------- display ----------

const fmt = (opts: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat(undefined, opts);
const short = fmt({ month: "short", day: "numeric" });
const withWeekday = fmt({ weekday: "short", month: "short", day: "numeric" });
const withYear = fmt({ month: "short", day: "numeric", year: "numeric" });
const monthLong = fmt({ month: "long", year: "numeric" });
const monthName = fmt({ month: "long" });

/** "Oct 13" (adds the year when it isn't this year). */
export function shortDay(d: Day, now: Day = today()): string {
  return (d.slice(0, 4) === now.slice(0, 4) ? short : withYear).format(localDate(d));
}

/** "Jan 4", with the year only when it's far enough away to need it, so a date just past New Year stays short. */
export function nearDay(d: Day, now: Day = today()): string {
  return (Math.abs(daysBetween(now, d)) < 300 ? short : withYear).format(localDate(d));
}

/** "Thu, Oct 15". */
export function weekdayDay(d: Day): string {
  return withWeekday.format(localDate(d));
}

/** "Today", "Yesterday", "Tomorrow", or "Thu, Oct 15". */
export function relativeDay(d: Day, now: Day = today()): string {
  const diff = daysBetween(now, d);
  if (diff === 0) return "Today";
  if (diff === -1) return "Yesterday";
  if (diff === 1) return "Tomorrow";
  return d.slice(0, 4) === now.slice(0, 4) ? weekdayDay(d) : withYear.format(localDate(d));
}

/** "October 2026", or just "October" for this year. */
export function monthTitle(ym: YearMonth, now: Day = today()): string {
  const date = localDate(ym + "-15");
  return ym.slice(0, 4) === now.slice(0, 4) ? monthName.format(date) : monthLong.format(date);
}
