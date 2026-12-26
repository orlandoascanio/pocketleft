// The money logic, ported from Pocket for Mac (PocketCore/Engine.swift) so both apps agree to the cent.
// Ledger functions mutate the ledger they're given; callers pass a copy.
import { CATEGORY_START, INCOME_IDS, SPENDING_IDS, categoryKey } from "./categories";
import { addDays, daysBetween, isDay, monthContains, type Day, type YearMonth } from "./day";
import type { Cents } from "./money";
import {
  CADENCES, ruleFinished, ruleNext, step,
  type Cadence, type Entry, type Ledger, type Occurrence, type Rule,
} from "./models";

const GUARD = 400;

export const balanceOf = (entries: Entry[]): Cents => entries.reduce((sum, e) => sum + e.cents, 0);

/** Newest first (by day, then by when it was entered). */
export function sortEntries(entries: Entry[]): Entry[] {
  return [...entries].sort((a, b) => (a.day === b.day ? (a.created < b.created ? 1 : a.created > b.created ? -1 : 0) : a.day < b.day ? 1 : -1));
}

export function nowStamp(): string {
  // Second precision: Pocket for Mac reads ISO 8601 without fractional seconds.
  return new Date().toISOString().replace(/\.\d{3}Z$/, "Z");
}

// ---------- repeating money ----------

/** Logs every automatic payment that is due on or before `today`. Returns what it logged. */
export function postDue(l: Ledger, today: Day, newID: () => string): Entry[] {
  const logged: Entry[] = [];
  for (const r of l.rules) {
    if (!r.active || !r.auto) continue;
    let guard = 0;
    while (!ruleFinished(r) && ruleNext(r) <= today && guard < GUARD) {
      const e: Entry = { id: newID(), cents: r.cents, label: r.label, day: ruleNext(r), category: r.category, ruleID: r.id, created: nowStamp() };
      l.entries.push(e);
      logged.push(e);
      r.posted += 1;
      guard += 1;
    }
  }
  return logged;
}

/**
 * Edit a rule. Changing how often or the next date restarts the schedule from `next`;
 * `left` counts the payments still to come, including the next one (undefined = no end).
 */
export function updateRule(
  l: Ledger, id: string,
  edit: { cents: Cents; label: string; cadence: Cadence; next: Day; left?: number; category?: string; auto: boolean },
  today: Day, newID: () => string,
) {
  const r = l.rules.find((x) => x.id === id);
  if (!r) return;
  if (edit.cadence !== r.cadence || edit.next !== ruleNext(r)) {
    r.anchor = edit.next;
    r.posted = 0;
    r.cadence = edit.cadence;
    r.total = edit.left;
  } else {
    r.total = edit.left === undefined ? undefined : r.posted + edit.left;
  }
  r.cents = edit.cents;
  r.label = edit.label;
  r.category = edit.category;
  r.auto = edit.auto;
  postDue(l, today, newID);
}

/** Stops a rule. Payments already logged stay in history. */
export function removeRule(l: Ledger, id: string) {
  l.rules = l.rules.filter((r) => r.id !== id);
  for (const e of l.entries) if (e.ruleID === id) delete e.ruleID;
}

/** "Got it": log the next payment now with the real amount and date (early, late, or different). */
export function settle(l: Ledger, id: string, cents: Cents | undefined, day: Day, today: Day, newID: () => string): Entry | null {
  const r = l.rules.find((x) => x.id === id);
  if (!r || ruleFinished(r)) return null;
  const e: Entry = { id: newID(), cents: cents ?? r.cents, label: r.label, day, category: r.category, ruleID: r.id, created: nowStamp() };
  l.entries.push(e);
  r.posted += 1;
  postDue(l, today, newID);
  return e;
}

/** "Skip this one": the next payment won't happen. */
export function skip(l: Ledger, id: string) {
  const r = l.rules.find((x) => x.id === id);
  if (r && !ruleFinished(r)) r.posted += 1;
}

/** Pause or resume. Resuming doesn't back-log what was missed while paused. */
export function setActive(l: Ledger, id: string, active: boolean, today: Day, newID: () => string) {
  const r = l.rules.find((x) => x.id === id);
  if (!r) return;
  if (active && !r.active) {
    let guard = 0;
    while (!ruleFinished(r) && ruleNext(r) < today && guard < GUARD) {
      r.posted += 1;
      guard += 1;
    }
  }
  r.active = active;
  postDue(l, today, newID);
}

/** How many days ahead payments are known. A forecast past this would miss some. */
export const HORIZON = 366;

/** Every active payment from now until `today + days`, including overdue ones still waiting. */
export function upcoming(rules: Rule[], today: Day, days: number): Occurrence[] {
  const horizon = addDays(today, days);
  const out: Occurrence[] = [];
  for (const r of rules) {
    if (!r.active || ruleFinished(r)) continue;
    for (let g = 0; g < GUARD; g++) {
      if (r.total !== undefined && r.posted + g >= r.total) break;
      const d = step(r.cadence, r.anchor, r.posted + g);
      if (d > horizon) break;
      out.push({ ruleID: r.id, label: r.label, cents: r.cents, category: r.category, day: d, overdue: d <= today, isNext: g === 0 });
    }
  }
  return sortOccurrences(out);
}

export function sortOccurrences(list: Occurrence[]): Occurrence[] {
  return list.sort((a, b) => (a.day === b.day ? a.label.localeCompare(b.label) : a.day < b.day ? -1 : 1));
}

/** Money that was due but hasn't been confirmed (the next one per rule). */
export const waiting = (list: Occurrence[], today: Day) => list.filter((o) => o.isNext && o.day <= today);

// ---------- forecast ----------

export interface Projection {
  today: Day;
  end: Day;
  days: number;
  /** Everyday spending counted in, in cents a day (0 = scheduled payments only). */
  everyday: Cents;
  start: Cents;
  endBalance: Cents;
  /** `before` is the balance just before that day's payments land (after everyday spending). */
  points: { day: Day; before: Cents; balance: Cents; events: Occurrence[] }[];
  steps: { occurrence: Occurrence; after: Cents }[];
  hitZero?: Day;
  backAbove?: Occurrence;
  lowDay: Day;
  lowBalance: Cents;
}

/** Unscheduled spending, week by week. No two weeks are alike, so it's an expected amount and how far from it they land. */
export interface EverydaySpending {
  /** What to expect in a week. */
  weekly: Cents;
  /** Most weeks land between these two. */
  low: Cents;
  high: Cents;
  /** What each full week came to, oldest first. */
  history: Cents[];
  /** `weekly` spread evenly, for a forecast that moves day by day. Not what any one day costs. */
  perDay: Cents;
}

/** Spending nobody scheduled. */
const isEveryday = (e: Entry) => e.cents < 0 && !e.ruleID && e.category !== CATEGORY_START;

/**
 * What you usually spend on things nobody scheduled (food, shopping, games…), so the forecast isn't only bills.
 * It's the average of the last full weeks (up to `maxWeeks`, ending yesterday), with the unusual ones at both ends
 * pulled in to the nearest usual one, so one big purchase doesn't skew it. Needs two full weeks since the first entry;
 * null until then, or when nothing unscheduled was spent.
 */
export function everydaySpending(entries: Entry[], today: Day, maxWeeks = 12): EverydaySpending | null {
  if (!entries.length) return null;
  const first = entries.reduce((min, e) => (e.day < min ? e.day : min), entries[0].day);
  const weeks = Math.min(maxWeeks, Math.floor(daysBetween(first, today) / 7));
  if (weeks < 2) return null;
  const start = addDays(today, -7 * weeks);
  const totals: number[] = new Array(weeks).fill(0);
  for (const e of entries) {
    if (isEveryday(e) && e.day >= start && e.day < today) {
      totals[Math.floor((daysBetween(e.day, today) - 1) / 7)] -= e.cents;
    }
  }
  const sorted = [...totals].sort((a, b) => a - b);
  // About one week in ten at each end, and always one once there are enough to tell.
  const unusual = weeks < 3 ? 0 : Math.max(1, Math.round(weeks * 0.1));
  const low = sorted[unusual], high = sorted[weeks - 1 - unusual];
  const weekly = Math.round(sorted.reduce((sum, w) => sum + Math.min(Math.max(w, low), high), 0) / weeks);
  if (weekly <= 0) return null;
  return { weekly, low, high, history: totals.reverse(), perDay: Math.round(weekly / 7) };
}

/** Fewer than five weeks say nothing about how much they vary. */
export const knowsRange = (s: EverydaySpending) => s.history.length >= 5 && s.high > s.low;

/**
 * How far under and over the expected amount the spending of the next `days` is likely to be.
 * Good and bad weeks partly cancel out, so it grows slower than the total; the second part is for the average itself being off.
 * The width was set by simulation: about 8 totals in 10 land inside with ten weeks of history, and fewer weeks widen it.
 */
export function swing(s: EverydaySpending, days: number): { under: Cents; over: Cents } {
  if (!knowsRange(s) || days <= 0) return { under: 0, over: 0 };
  const weeks = s.history.length, ahead = days / 7;
  const width = (16 / Math.min(weeks, 10)) * Math.sqrt(ahead + (ahead * ahead) / weeks);
  return { under: Math.min(Math.trunc((s.weekly - s.low) * width), s.perDay * days), over: Math.trunc((s.high - s.weekly) * width) };
}

/** The likely balances of a day, on either side of its payments. */
export interface LikelyRange { day: Day; afterPayments: boolean; low: Cents; high: Cents }

/** Where the balance is likely to be each day, given how much everyday spending varies. Empty when it isn't counted. */
export function likely(p: Projection, s: EverydaySpending | null): LikelyRange[] {
  if (!s || p.everyday <= 0 || !knowsRange(s)) return [];
  const out: LikelyRange[] = [];
  let next = 0, balance = p.start, from = 0;
  // Enough for a smooth edge; the days with payments are always there.
  const every = Math.max(1, Math.floor(p.days / 90));
  for (let ahead = 0; ahead <= p.days; ahead++) {
    const day = addDays(p.today, ahead);
    const { under, over } = swing(s, ahead);
    const add = (value: Cents, afterPayments: boolean) => out.push({ day, afterPayments, low: value - over, high: value + under });
    const before = balance - p.everyday * (ahead - from);
    let lands = false;
    while (next < p.points.length && p.points[next].day <= day) {
      balance = p.points[next].balance;
      from = ahead;
      next += 1;
      lands = true;
    }
    if (lands) {
      add(ahead === 0 ? p.start : before, false);
      add(balance, true);
    } else if (ahead % every === 0 || ahead === p.days) add(before, true);
  }
  return out;
}

/**
 * The balance from today to `today + days`: scheduled payments land on their day, and `everyday` (cents a day)
 * goes out every day after today.
 */
export function project(balance: Cents, list: Occurrence[], today: Day, days: number, everyday: Cents = 0): Projection {
  const end = addDays(today, days);
  const events = sortOccurrences(list.filter((o) => o.day <= end).map((o) => (o.overdue ? { ...o, day: today } : o)));
  let bal = balance;
  let spentThrough = today;
  const points: Projection["points"] = [{ day: today, before: balance, balance, events: [] }];
  const steps: Projection["steps"] = [];
  let hitZero: Day | undefined;
  let backAbove: Occurrence | undefined;
  let low = { day: today, balance };
  // Everyday spending up to `day`, noting the day it first takes the balance below zero.
  const spend = (day: Day) => {
    if (day <= spentThrough) return;
    if (everyday > 0) {
      const after = bal - everyday * daysBetween(spentThrough, day);
      if (bal >= 0 && after < 0 && !hitZero) hitZero = addDays(spentThrough, Math.floor(bal / everyday) + 1);
      bal = after;
      if (bal < low.balance) low = { day, balance: bal };
    }
    spentThrough = day;
  };
  for (const e of events) {
    spend(e.day);
    const before = bal;
    bal += e.cents;
    steps.push({ occurrence: e, after: bal });
    const last = points[points.length - 1];
    if (points.length > 1 && last.day === e.day) {
      last.balance = bal;
      last.events.push(e);
    } else {
      points.push({ day: e.day, before, balance: bal, events: [e] });
    }
    if (before >= 0 && bal < 0 && !hitZero) hitZero = e.day;
    if (before < 0 && bal >= 0 && !backAbove) backAbove = e;
    if (bal < low.balance) low = { day: e.day, balance: bal };
  }
  spend(end);
  return { today, end, days, everyday, start: balance, endBalance: bal, points, steps, hitZero, backAbove, lowDay: low.day, lowBalance: low.balance };
}

/** What there is until the next income, going by the lowest balance before it arrives. `start + income - bills - usual` is that balance. */
export interface UntilIncome {
  start: Cents;
  /** Money in and out on the way down to the lowest point. Payments after it don't matter: income has covered them by then. */
  income: Cents;
  bills: Cents;
  lowDay: Day;
  /** Whether `bills` is every payment before the income. */
  allBills: boolean;
  /** What usually gets spent by then, on things nobody scheduled. */
  usual: Cents;
  /** What's left to live on: the balance without the bills. Negative when they don't fit. */
  left: Cents;
}

/**
 * The balance without the bills due before `payday`. Income that waits for a confirmation isn't counted, and today
 * keeps room for its usual spending. null when payday isn't ahead.
 */
export function untilIncome(s: Forecastable, payday: Day, everyday: Cents): UntilIncome | null {
  const { today } = s;
  if (payday <= today) return null;
  const unconfirmed = new Set(s.rules.filter((r) => !r.auto && r.cents > 0).map((r) => r.id));
  const events = s.upcoming
    .filter((o) => o.day < payday && !unconfirmed.has(o.ruleID))
    .map((o) => ({ cents: o.cents, day: o.day < today ? today : o.day }))
    // On a day with both, count the payment first: the income may land later that day.
    .sort((a, b) => (a.day === b.day ? a.cents - b.cents : a.day < b.day ? -1 : 1));
  const spentToday = s.entries.reduce((sum, e) => (e.day === today && isEveryday(e) ? sum - e.cents : sum), 0);
  let balance = s.balance - Math.max(0, everyday - spentToday);
  let through = today, income = 0, bills = 0;
  let low = { balance, day: today, income, bills };
  const note = (day: Day) => { if (balance < low.balance) low = { balance, day, income, bills }; };
  for (const e of [...events, { cents: 0, day: addDays(payday, -1) }]) {
    balance -= everyday * daysBetween(through, e.day);
    note(e.day);
    balance += e.cents;
    if (e.cents > 0) income += e.cents; else bills -= e.cents;
    note(e.day);
    through = e.day;
  }
  const left = s.balance + low.income - low.bills;
  return { start: s.balance, income: low.income, bills: low.bills, lowDay: low.day, allBills: low.bills === bills, usual: left - low.balance, left };
}

/** The next income that's scheduled. The biggest, when a day has more than one. */
export function nextIncome(list: Occurrence[], today: Day): Occurrence | undefined {
  const first = list.find((o) => o.cents > 0 && o.day > today);
  return first && list.reduce((best, o) => (o.day === first.day && o.cents > best.cents ? o : best), first);
}

/** Goes after "until" or "before". "Payday" reads as the day to pay things, so this says what's coming instead. */
export const incomeName = (o: Occurrence): string =>
  (/paycheck|pay check|salary|payroll|wage/i.test(o.label) ? "your next paycheck" : "your next income");

// ---------- can I afford it? ----------

/** What a forecast is made from. */
export interface Forecastable {
  today: Day;
  balance: Cents;
  upcoming: Occurrence[];
  entries: Entry[];
  rules: { id: string; cents: Cents; auto: boolean }[];
}

/** An amount and the day it would go out. */
export interface PurchaseIdea { cents: Cents; day: Day }

/**
 * Whether a purchase is affordable, and what decides it. It's about what the purchase changes: a shortfall that comes
 * before it, or that's coming just the same without it, isn't held against it.
 */
export type PurchaseVerdict =
  | { kind: "yes"; note?: { kind: "untilIncome"; left: Cents } | { kind: "shortBefore" | "shortAnyway"; day: Day } }
  /** It takes a good part of what's there at the lowest point, and a more expensive week than usual could do the rest. */
  | { kind: "tight"; lowest: Cents; day: Day }
  /** The bills are covered, but not the usual everyday spending until the next income. */
  | { kind: "spendLess"; left: Cents; usual: Cents }
  /** The same, further out than the next income. */
  | { kind: "spendLessBy"; day: Day; insteadOf?: Day }
  /** It counts on income that hasn't been confirmed. */
  | { kind: "needsIncome"; cents: Cents }
  | { kind: "missesBill"; day: Day; bill: string }
  | { kind: "notEnough"; have: Cents; day: Day }
  /** The bills aren't covered with or without it. */
  | { kind: "alreadyShort"; day: Day };

/** The forecast with and without a purchase someone is considering. */
export interface PurchaseCheck {
  before: Projection;
  after: Projection;
  verdict: PurchaseVerdict;
}

/** The lowest each day gets, from `from` on. */
function dailyLows(p: Projection, from: Day): { day: Day; balance: Cents }[] {
  const landing = new Map<Day, Cents>();
  for (const st of p.steps) landing.set(st.occurrence.day, Math.min(st.after, landing.get(st.occurrence.day) ?? Infinity));
  const out: { day: Day; balance: Cents }[] = [];
  let at = 0;
  for (let day = from; day <= p.end; day = addDays(day, 1)) {
    while (at + 1 < p.points.length && p.points[at + 1].day <= day) at += 1;
    const balance = p.points[at].balance - p.everyday * daysBetween(p.points[at].day, day);
    out.push({ day, balance: Math.min(balance, landing.get(day) ?? Infinity) });
  }
  return out;
}

/** The lowest balance from `day` on, and when it comes. */
export const lowestFrom = (p: Projection, day: Day) => dailyLows(p, day).reduce((low, d) => (d.balance < low.balance ? d : low));
/** The first day from `day` on that ends or passes below zero. */
const firstBelowZero = (p: Projection, day: Day) => dailyLows(p, day).find((d) => d.balance < 0);

/**
 * Compares the forecast over `days` (stretched to cover two weeks past the purchase) with and without it. Saves nothing.
 * `counted`: whether the forecast includes everyday spending. What's left until the next income is always compared with it.
 */
export function checkPurchase(idea: PurchaseIdea, s: Forecastable, days: number, spending: EverydaySpending | null, counted: boolean): PurchaseCheck {
  const { today, balance } = s, { day } = idea;
  const span = Math.min(Math.max(days, daysBetween(today, day) + 14), HORIZON);
  const everyday = counted && spending ? spending.perDay : 0;
  const purchase: Occurrence = { ruleID: "purchase", label: "Purchase", cents: -idea.cents, day, overdue: day <= today, isNext: true };
  const trial = [...s.upcoming, purchase];
  const before = project(balance, s.upcoming, today, span, everyday);
  const after = project(balance, trial, today, span, everyday);
  return { before, after, verdict: purchaseVerdict() };

  function purchaseVerdict(): PurchaseVerdict {
    /** Moving a shortfall by less than this doesn't change much. */
    const week = 7;
    let anyway: Day | undefined;

    // The bills alone. These are amounts and dates someone entered, so this is the only thing that says no.
    const bills = project(balance, s.upcoming, today, span), billsAfter = project(balance, trial, today, span);
    const short = firstBelowZero(billsAfter, day);
    if (short) {
      const already = firstBelowZero(bills, day);
      if (already && daysBetween(day, already.day) <= 31) return { kind: "alreadyShort", day: already.day };
      if (already && daysBetween(short.day, already.day) <= week) {
        anyway = already.day;
      } else {
        const bill = billsAfter.steps.find((st) => st.occurrence.day === short.day && st.occurrence.cents < 0 && st.occurrence.ruleID !== purchase.ruleID);
        if (!bill) return { kind: "notEnough", have: bills.points.reduce((have, p) => (p.day <= day ? p.balance : have), balance), day };
        return { kind: "missesBill", day: short.day, bill: bill.occurrence.label };
      }
    }
    const isLate = (o: Occurrence) => o.overdue && o.cents > 0 && o.day < today;
    const late = s.upcoming.filter(isLate).reduce((sum, o) => sum + o.cents, 0);
    if (!anyway && late > 0 && firstBelowZero(project(balance, trial.filter((o) => !isLate(o)), today, span), day)) return { kind: "needsIncome", cents: late };

    // Until the next income, against what's usually spent.
    let note: Extract<PurchaseVerdict, { kind: "yes" }>["note"];
    const next = nextIncome(s.upcoming, today);
    if (next && day < next.day) {
      const perDay = spending?.perDay ?? 0;
      const now = untilIncome(s, next.day, perDay), then = untilIncome({ ...s, upcoming: trial }, next.day, perDay);
      if (now && then && then.left - then.usual < now.left - now.usual) {
        const { left, usual } = then;
        if (left < 0) {
          const unconfirmed = new Set(s.rules.filter((r) => !r.auto && r.cents > 0).map((r) => r.id));
          return { kind: "needsIncome", cents: s.upcoming.reduce((sum, o) => (o.day < next.day && unconfirmed.has(o.ruleID) ? sum + o.cents : sum), 0) };
        }
        if (left < usual) return { kind: "spendLess", left, usual };
        note = { kind: "untilIncome", left };
      }
    }

    // Further out, at the usual pace.
    if (everyday > 0 && !anyway) {
      const runsOut = firstBelowZero(after, day);
      if (runsOut) {
        const already = firstBelowZero(before, day);
        if (!already || daysBetween(runsOut.day, already.day) > week) return { kind: "spendLessBy", day: runsOut.day, insteadOf: already?.day };
        anyway = already.day;
      }
    }
    if (anyway) return { kind: "yes", note: { kind: "shortAnyway", day: anyway } };

    // A small purchase isn't what makes it tight.
    if (idea.cents * 4 >= lowestFrom(before, day).balance && likely(after, spending).some((r) => r.day >= day && r.low < 0)) {
      const lowest = lowestFrom(after, day);
      return { kind: "tight", lowest: lowest.balance, day: lowest.day };
    }
    const earlier = day > today ? firstBelowZero(before, today) : undefined;
    if (earlier && earlier.day < day) return { kind: "yes", note: { kind: "shortBefore", day: earlier.day } };
    return note ? { kind: "yes", note } : { kind: "yes" };
  }
}

/**
 * Roughly how many months the balance lasts at the usual pace: `everyday` spending plus repeating money
 * averaged per month. null when nothing is left, or when money isn't going down at that pace.
 */
export function monthsLeft(balance: Cents, everyday: Cents, repeating: { cents: Cents; cadence: Cadence }[]): number | null {
  if (balance <= 0) return null;
  const monthly = (everyday * 365.25) / 12 - repeating.reduce((sum, r) => sum + r.cents * CADENCES[r.cadence].perMonth, 0);
  return monthly > 0 ? balance / monthly : null;
}

export type Runway =
  | { kind: "backAboveOnce"; label: string }
  | { kind: "backAboveOn"; day: Day }
  | { kind: "belowForWholeRange" }
  | { kind: "runsOut"; day: Day }
  | { kind: "lastsPast"; day: Day };

export function runway(p: Projection): Runway {
  if (p.start < 0) {
    if (p.backAbove) return p.backAbove.overdue ? { kind: "backAboveOnce", label: p.backAbove.label } : { kind: "backAboveOn", day: p.backAbove.day };
    return { kind: "belowForWholeRange" };
  }
  if (p.hitZero) return { kind: "runsOut", day: p.hitZero };
  return { kind: "lastsPast", day: p.end };
}

export const runwayWarns = (r: Runway) => r.kind === "belowForWholeRange" || r.kind === "runsOut";

// ---------- insights ----------

export interface CategoryTotal { category: string; cents: Cents; count: number }
export interface Summary { spent: Cents; income: Cents; byCategory: CategoryTotal[]; incomeByCategory: CategoryTotal[] }

/** Spending and money in for a month (or all time when null). The starting balance isn't income. */
export function summary(entries: Entry[], month: YearMonth | null): Summary {
  let spent = 0;
  let income = 0;
  const out = new Map<string, [Cents, number]>();
  const into = new Map<string, [Cents, number]>();
  for (const e of entries) {
    if (e.category === CATEGORY_START || (month && !monthContains(month, e.day))) continue;
    const c = categoryKey(e.category, e.cents);
    if (e.cents > 0) {
      income += e.cents;
      const cur = into.get(c) ?? [0, 0];
      into.set(c, [cur[0] + e.cents, cur[1] + 1]);
    } else {
      spent -= e.cents;
      const cur = out.get(c) ?? [0, 0];
      out.set(c, [cur[0] - e.cents, cur[1] + 1]);
    }
  }
  const rows = (by: Map<string, [Cents, number]>) =>
    [...by].map(([category, [cents, count]]) => ({ category, cents, count }))
      .sort((a, b) => b.cents - a.cents || a.category.localeCompare(b.category));
  return { spent, income, byCategory: rows(out), incomeByCategory: rows(into) };
}

/** Spending this month, for the line under the balance. */
export function spentIn(entries: Entry[], month: YearMonth): Cents {
  let total = 0;
  for (const e of entries) {
    if (e.cents < 0 && e.category !== CATEGORY_START && monthContains(month, e.day)) {
      total -= e.cents;
    }
  }
  return total;
}

/** The category most often used with labels starting like `prefix` (so "valo" picks Games). */
export function guessCategory(prefix: string, income: boolean, entries: Entry[], presets: { label: string; category?: string }[]): string | undefined {
  const q = prefix.trim().toLowerCase();
  if (q.length < 3) return undefined;
  const allowed = income ? INCOME_IDS : SPENDING_IDS;
  for (const p of presets) {
    if (p.category !== undefined && allowed.has(p.category) && p.label.toLowerCase().startsWith(q)) return p.category;
  }
  let best: Entry | undefined;
  for (const e of entries) {
    if (e.category === undefined || !allowed.has(e.category)) continue;
    if (best && (e.day < best.day || (e.day === best.day && e.created <= best.created))) continue;
    if (e.label.toLowerCase().startsWith(q)) best = e;
  }
  return best?.category;
}

// ---------- checking outside data ----------

const ISO_CURRENCY = /^[A-Z]{3}$/;

/** Check external data (an imported file) before it can replace the saved ledger. */
export function validateLedger(raw: unknown): Ledger {
  const fail = (m: string): never => { throw new Error(m); };
  if (!raw || typeof raw !== "object") fail("This isn't a Pocket file.");
  const l = raw as Ledger;
  if (l.version !== 1) fail("This file uses an unsupported Pocket version.");
  if (typeof l.currency !== "string" || !ISO_CURRENCY.test(l.currency)) fail("This file has an unrecognized currency.");
  if (!Array.isArray(l.entries) || !Array.isArray(l.rules) || !Array.isArray(l.presets)) fail("This isn't a Pocket file.");
  const unique = (xs: { id: string }[]) => new Set(xs.map((x) => x.id)).size === xs.length;
  if (!unique(l.entries) || !unique(l.rules) || !unique(l.presets)) fail("This file contains duplicate identifiers.");
  const amount = (c: unknown) => Number.isInteger(c) && Math.abs(c as number) <= 99_999_999_999;
  for (const e of l.entries) {
    if (typeof e.id !== "string" || !amount(e.cents) || typeof e.label !== "string" || !isDay(e.day)) fail("This file contains an amount or date Pocket can't read.");
  }
  for (const r of l.rules) {
    if (typeof r.id !== "string" || !amount(r.cents) || !isDay(r.anchor) || !(typeof r.cadence === "string" && Object.hasOwn(CADENCES, r.cadence))) {
      fail("This file contains an invalid payment schedule.");
    }
    const count = (n: unknown) => Number.isInteger(n) && (n as number) >= 0 && (n as number) <= 1_000_000;
    if (!count(r.posted) || (r.total != null && (!count(r.total) || r.posted > r.total))) {
      fail("This file contains an invalid payment schedule.");
    }
  }
  for (const p of l.presets) {
    if (p.sign !== 1 && p.sign !== -1) fail("This file contains an invalid quick-add direction.");
    if (p.cents != null && !(amount(p.cents) && p.cents > 0)) fail("This file contains an invalid quick-add amount.");
  }
  // Swift writes no key for nil; JSON from elsewhere may carry nulls. Normalize to missing.
  const clean = <T extends object>(o: T): T => Object.fromEntries(Object.entries(o).filter(([, v]) => v !== null)) as T;
  return {
    version: 1,
    currency: l.currency,
    entries: l.entries.map(clean),
    rules: l.rules.map((r) => clean({ ...r, active: r.active !== false, auto: r.auto !== false })),
    presets: l.presets.map(clean),
  };
}
