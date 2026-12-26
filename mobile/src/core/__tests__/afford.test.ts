// Mirrors Pocket for Mac's WhatIfTests.swift, so both apps give the same answer.
import { addDays, nearDay } from "../day";
import * as engine from "../engine";
import type { Entry, Rule } from "../models";

let n = 0;
const id = () => `ID-${++n}`;
const TODAY = "2026-11-23"; // A Monday.
const entry = (cents: number, label: string, day: string, extra: Partial<Entry> = {}): Entry =>
  ({ id: id(), cents, label, day, created: "2026-10-11T12:00:00Z", ...extra });
const rule = (r: Partial<Rule> & Pick<Rule, "cents" | "label" | "cadence" | "anchor">): Rule =>
  ({ id: id(), posted: 0, active: true, auto: true, created: "2026-10-11T12:00:00Z", ...r });
const pocket = (balance: number, rules: Rule[], today = TODAY, more: Entry[] = []): engine.Forecastable => {
  const entries = [entry(balance, "Starting balance", today, { category: "start" }), ...more];
  return { today, entries, balance: engine.balanceOf(entries), rules, upcoming: engine.upcoming(rules, today, engine.HORIZON) };
};
const ask = (s: engine.Forecastable, cents: number, day: string, days = 30, spending: engine.EverydaySpending | null = null, counted = true) =>
  engine.checkPurchase({ cents, day }, s, days, spending, counted);

const rentThenPay = () => pocket(100_000, [
  rule({ cents: -80_000, label: "Rent", cadence: "monthly", anchor: "2026-11-26" }),
  rule({ cents: 150_000, label: "Paycheck", cadence: "biweekly", anchor: "2026-11-27" }),
]);

test("compares the forecast with and without the purchase, and saves nothing", () => {
  const s = rentThenPay();
  const check = ask(s, 20_000, "2026-11-25");
  expect(check.before.lowBalance).toBe(20_000);
  expect(check.after.lowBalance).toBe(0);
  expect(check.after.lowDay).toBe("2026-11-26");
  expect(check.verdict).toEqual({ kind: "yes", note: { kind: "untilIncome", left: 0 } }); // Zero is not below zero.
  expect(s.upcoming.some((o) => o.ruleID === "purchase")).toBe(false);
  expect(ask(s, 30_000, "2026-11-25").verdict).toEqual({ kind: "missesBill", day: "2026-11-26", bill: "Rent" });
  // A purchase after the next income doesn't change what's left until it.
  expect(ask(s, 5_000, "2026-11-28").verdict).toEqual({ kind: "yes" });
});

test("a purchase today counts right away", () => {
  const check = ask(pocket(10_000, []), 4_000, TODAY);
  expect(check.after.lowBalance).toBe(6_000);
  expect(check.after.endBalance).toBe(6_000);
  expect(ask(pocket(10_000, []), 10_001, TODAY).verdict).toEqual({ kind: "notEnough", have: 10_000, day: TODAY });
});

test("the range stretches to cover a later purchase, up to the payments that are known", () => {
  const s = pocket(10_000, []);
  const check = ask(s, 2_000, addDays(TODAY, 100));
  expect(check.after.end).toBe(addDays(TODAY, 114));
  expect(check.after.endBalance).toBe(8_000);
  expect(ask(s, 2_000, addDays(TODAY, 365)).after.end).toBe(addDays(TODAY, engine.HORIZON));
  expect(ask(s, 2_000, addDays(TODAY, 365)).after.endBalance).toBe(8_000);
});

// ---------- the answer ----------

/** $1,763.71, rent and small bills of $1,480.47, a paycheck on Jan 4, and about $24 a day: the numbers someone asked about. */
const DEC26 = "2026-12-26";
const usual: engine.EverydaySpending = { weekly: 16_660, low: 12_700, high: 23_900, history: new Array(10).fill(16_660), perDay: 2_380 };
const household = (late = false, more: Rule[] = []) => pocket(176_371, [
  rule({ cents: -148_047, label: "Rent", cadence: "monthly", anchor: "2026-12-31" }),
  rule({ cents: 145_000, label: "Paycheck", cadence: "biweekly", anchor: "2027-01-04" }),
  ...(late ? [rule({ cents: 45_000, label: "Client", cadence: "monthly", anchor: "2026-12-23", total: 1, auto: false })] : []),
  ...more,
], DEC26);
const answer = (s: engine.Forecastable, cents: number, day: string, days = 30, spending: engine.EverydaySpending | null = usual) =>
  ask(s, cents, day, days, spending).verdict;

test("the answer goes from yes to no as the price grows", () => {
  const s = household();
  expect(answer(s, 500, DEC26)).toEqual({ kind: "yes", note: { kind: "untilIncome", left: 27_824 } });
  // $283.24 after rent, less $50 and eight days of $23.80. The forecast starts counting everyday spending tomorrow.
  expect(answer(s, 5_000, DEC26)).toEqual({ kind: "tight", lowest: 4_284, day: "2027-01-03" });
  expect(answer(s, 20_000, "2026-12-28")).toEqual({ kind: "spendLess", left: 8_324, usual: 21_420 });
  expect(answer(s, 30_000, "2026-12-28")).toEqual({ kind: "missesBill", day: "2026-12-31", bill: "Rent" });
  expect(answer(s, 200_000, "2026-12-28")).toEqual({ kind: "notEnough", have: 176_371, day: "2026-12-28" });
});

test("a low point before the purchase is not held against it", () => {
  for (const days of [30, 91, 182, 365]) expect(answer(household(), 100, "2027-02-18", days)).toEqual({ kind: "yes" });
  const s = household(false, [rule({ cents: -40_000, label: "Car", cadence: "monthly", anchor: "2027-01-02", total: 1 })]);
  expect(answer(s, 100, "2027-02-18")).toEqual({ kind: "yes", note: { kind: "shortBefore", day: "2027-01-02" } });
  expect(answer(s, 100, DEC26)).toEqual({ kind: "alreadyShort", day: "2027-01-02" });
});

test("a shortfall far away only counts when the purchase moves it", () => {
  const s = pocket(600_000, [], DEC26);
  const runsOut = addDays(DEC26, Math.floor(600_000 / 2_380) + 1);
  expect(answer(s, 500, DEC26, 365)).toEqual({ kind: "yes", note: { kind: "shortAnyway", day: runsOut } });
  expect(answer(s, 200_000, DEC26, 365)).toEqual({ kind: "spendLessBy", day: addDays(DEC26, Math.floor(400_000 / 2_380) + 1), insteadOf: runsOut });
});

test("the answer can depend on late income", () => {
  expect(answer(household(true), 30_000, "2026-12-28")).toEqual({ kind: "needsIncome", cents: 45_000 });
  expect(answer(household(true), 500, "2026-12-28")).toEqual({ kind: "yes", note: { kind: "untilIncome", left: 27_824 } });
});

test("without history only the bills decide", () => {
  expect(answer(household(), 28_324, "2026-12-28", 30, null)).toEqual({ kind: "yes", note: { kind: "untilIncome", left: 0 } });
  expect(answer(household(), 28_325, "2026-12-28", 30, null)).toEqual({ kind: "missesBill", day: "2026-12-31", bill: "Rent" });
});

// ---------- left until the next income ----------

test("what's left is the balance without the bills, and usual spending is compared with it", () => {
  const s = rentThenPay();
  // Mon to Thu at $10 a day, and rent on Thursday.
  expect(engine.untilIncome(s, "2026-11-27", 1_000)).toEqual({
    start: 100_000, income: 0, bills: 80_000, lowDay: "2026-11-26", allBills: true, usual: 4_000, left: 20_000,
  });
  // Something already bought today uses up today's part.
  const bought = pocket(100_000, s.rules as Rule[], TODAY, [entry(-600, "Lunch", TODAY, { category: "food" })]);
  expect(engine.untilIncome(bought, "2026-11-27", 1_000)).toMatchObject({ left: 19_400, usual: 3_400 });
  expect(engine.untilIncome(s, TODAY, 1_000)).toBeNull();
  // The comparison still happens when the forecast doesn't count everyday spending.
  const steady: engine.EverydaySpending = { weekly: 7_000, low: 7_000, high: 7_000, history: [7_000, 7_000], perDay: 1_000 };
  expect(ask(s, 18_000, "2026-11-25", 30, steady, false).verdict).toEqual({ kind: "spendLess", left: 2_000, usual: 4_000 });
});

test("only payments up to the lowest point count when income lands on the way", () => {
  const s = pocket(50_000, [
    rule({ cents: -40_000, label: "Rent", cadence: "monthly", anchor: "2026-11-24" }),
    rule({ cents: 90_000, label: "Refund", cadence: "monthly", anchor: "2026-11-25" }),
    rule({ cents: -5_000, label: "Phone", cadence: "monthly", anchor: "2026-11-26" }),
  ]);
  expect(engine.untilIncome(s, "2026-11-28", 0)).toMatchObject({ left: 10_000, bills: 40_000, income: 0, lowDay: "2026-11-24", allBills: false });
});

test("income that waits for a confirmation isn't counted", () => {
  const s = pocket(10_000, [
    rule({ cents: 50_000, label: "Client", cadence: "monthly", anchor: "2026-11-20", total: 1, auto: false }),
    rule({ cents: 50_000, label: "Pay", cadence: "monthly", anchor: "2026-11-30" }),
  ]);
  expect(engine.untilIncome(s, "2026-11-30", 0)?.left).toBe(10_000);
});

test("names the income it's waiting for", () => {
  const next = engine.nextIncome(household(true).upcoming, DEC26)!;
  expect([next.label, next.day, engine.incomeName(next)]).toEqual(["Paycheck", "2027-01-04", "your next paycheck"]);
  const client = engine.nextIncome(household(false, [rule({ cents: 5_000, label: "Client", cadence: "monthly", anchor: "2026-12-29" })]).upcoming, DEC26)!;
  expect([client.label, engine.incomeName(client)]).toEqual(["Client", "your next income"]);
  expect(engine.nextIncome([], DEC26)).toBeUndefined();
});

test("a date just past New Year doesn't need its year, and one a year away does", () => {
  expect(nearDay("2027-01-04", DEC26)).not.toMatch(/2027/);
  expect(nearDay("2027-12-26", DEC26)).toMatch(/2027/);
});
