import { useMemo } from "react";
import { shortDay, yearMonth } from "../core/day";
import { everydaySpending, likely, monthsLeft, project, runway, runwayWarns, spentIn, type EverydaySpending, type LikelyRange, type Projection, type Runway } from "../core/engine";
import type { Money } from "../core/money";
import { usePocket, type Range } from "../data/store";

export const RANGE_NAME: Record<Range, string> = { 30: "month", 91: "3 months", 182: "6 months", 365: "year" };
export const RANGE_SHORT: Record<Range, string> = { 30: "1M", 91: "3M", 182: "6M", 365: "1Y" };

/** What's usually spent on unscheduled things, from recent weeks of history. */
export function useEveryday(): EverydaySpending | null {
  const entries = usePocket((s) => s.entries);
  const today = usePocket((s) => s.today);
  return useMemo(() => everydaySpending(entries, today), [entries, today]);
}

/** Everyday spending the forecast counts, in cents a day. */
export function useForecastEveryday(): number {
  const e = useEveryday();
  const include = usePocket((s) => s.includeEveryday);
  return include && e ? e.perDay : 0;
}

export function useProjection(range?: Range): Projection {
  const balance = usePocket((s) => s.balance);
  const upcoming = usePocket((s) => s.upcoming);
  const today = usePocket((s) => s.today);
  const stateRange = usePocket((s) => s.range);
  const everyday = useForecastEveryday();
  const days = range ?? stateRange;
  return useMemo(() => project(balance, upcoming, today, days, everyday), [balance, upcoming, today, days, everyday]);
}

/** Where the balance is likely to be each day. Empty when everyday spending isn't counted, or there's too little history. */
export function useLikely(p: Projection): LikelyRange[] {
  const everyday = useEveryday();
  return useMemo(() => likely(p, everyday), [p, everyday]);
}

/** Roughly how many months the money lasts at the usual pace. */
export function useMonthsLeft(): number | null {
  const balance = usePocket((s) => s.balance);
  const rules = usePocket((s) => s.rules);
  const everyday = useForecastEveryday();
  return useMemo(
    () => monthsLeft(balance, everyday, rules.filter((r) => r.active && !r.once)),
    [balance, rules, everyday],
  );
}

/** "Money for about 7 months" */
export function monthsLeftText(months: number): string {
  if (months < 1) return "Money for less than a month";
  if (months < 24) { const n = Math.round(months); return `Money for about ${n} month${n === 1 ? "" : "s"}`; }
  return `Money for about ${Math.floor(months / 12)} years`;
}

export function runwayText(r: Runway, money: Money, range: Range): { lead: string; strong: string; warn: boolean } {
  const zero = money.whole(0);
  switch (r.kind) {
    case "backAboveOnce": return { lead: `Back above ${zero} once`, strong: `${r.label} pays`, warn: false };
    case "backAboveOn": return { lead: `Back above ${zero} on`, strong: shortDay(r.day), warn: false };
    case "belowForWholeRange": return { lead: `Below ${zero} for the next`, strong: RANGE_NAME[range], warn: true };
    case "runsOut": return { lead: "Runs out on", strong: shortDay(r.day), warn: true };
    case "lastsPast": return { lead: "Lasts past", strong: shortDay(r.day), warn: false };
  }
}

export function useRunway(money: Money) {
  const range = usePocket((s) => s.range);
  const p = useProjection();
  const r = runway(p);
  return { ...runwayText(r, money, range), warn: runwayWarns(r), projection: p };
}

export function useSpentThisMonth(): number {
  const entries = usePocket((s) => s.entries);
  const today = usePocket((s) => s.today);
  return useMemo(() => spentIn(entries, yearMonth(today)), [entries, today]);
}
