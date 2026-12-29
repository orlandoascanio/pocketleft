import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import vm from "node:vm";

const context = vm.createContext({});
vm.runInContext(readFileSync(new URL("../public/app/subscriptions.js", import.meta.url), "utf8"), context);
const { completeUpcoming, summarize, isSubscription, annualCost, costPer, annualWithout, monthlyWithout, runningTotal, chargesIn, occasionalCharges, colors, chargedInNext, renewals: renewalGroups, treemap, readableMap, membershipArgs } = context.PocketSubscriptions;
const base = { id: "music", amount: -9.99, label: "Music", cadence: "monthly", active: true, once: false, remaining: null, category: "subscriptions", next_on: "2026-11-08" };
assert.equal(isSubscription(base), true);
assert.equal(isSubscription({ ...base, subscription: false }), false);
assert.equal(isSubscription({ ...base, category: "apps", subscription: true }), true);
assert.equal(isSubscription({ ...base, amount: 9.99 }), false);
assert.equal(isSubscription({ ...base, once: true }), false);
assert.equal(isSubscription({ ...base, remaining: 0 }), false);

const rules = [
  ...Object.entries({ weekly: 52, biweekly: 26, monthly: 12, quarterly: 4, yearly: 1 }).map(([cadence]) => ({ ...base, id: cadence, amount: -1, cadence })),
  { ...base, id: "paused", amount: -100, active: false },
  { ...base, id: "rent", category: "bills", amount: -500 },
];
const renewals = [8, 15, 22, 29].map((day) => ({ recurring_id: "weekly", label: "Weekly", amount: -1, due_on: `2026-11-${String(day).padStart(2, "0")}` }));
renewals.push({ recurring_id: "weekly", label: "Weekly", amount: -1, due_on: "2026-12-06" }, { recurring_id: "weekly", label: "Weekly", amount: -1, due_on: "2026-12-13" });
renewals.push({ recurring_id: "monthly", label: "Monthly", amount: -1, due_on: "2026-11-02", overdue: true });
renewals.push({ recurring_id: "yearly", label: "Yearly", amount: -1, due_on: "2027-11-30" });
renewals.push({ recurring_id: "yearly", label: "Yearly", amount: -1, due_on: "2027-12-01" });
renewals.push({ recurring_id: "paused", label: "Paused", amount: -100, due_on: "2026-12-10" });
renewals.push({ recurring_id: "rent", label: "Rent", amount: -500, due_on: "2026-12-10" });
const before = JSON.stringify({ rules, renewals });
const summary = summarize(rules, renewals, "2026-11-05");
assert.equal(summary.active.length, 5);
assert.equal(summary.paused.length, 1);
assert.equal(summary.other.length, 1);
assert.equal(summary.annual, 9500);
assert.equal(summary.monthly, 792);
assert.equal(summary.byCost[0].id, "weekly");
const none = new Set(), weekly = new Set(["weekly"]);
assert.equal(annualWithout(summary, none), summary.annual);
assert.equal(annualWithout(summary, weekly), 9500 - 5200);
assert.equal(chargedInNext(summary, 30, none), 400, "Nov 8 to 29; December 6 is 31 days away and overdue isn't coming up");
assert.equal(chargedInNext(summary, 31, none), 500);
assert.equal(chargedInNext(summary, 30, weekly), 0);
assert.equal(JSON.stringify({ rules, renewals }), before, "Viewing Subscriptions must not change payments");

// 20 weekly payments still to confirm use up a third of the server's 61, so the year has to be completed here.
{
  const day = (n) => new Date(Date.UTC(2026, 10, 5 + n)).toISOString().slice(0, 10), today = day(0), end = day(397);
  const rule = { ...base, id: "waiting", cadence: "weekly", amount: -10, next_on: day(-140) };
  const list = (count) => Array.from({ length: count }, (_, i) => day(-140 + 7 * i)).filter((due_on) => due_on <= end)
    .map((due_on) => ({ recurring_id: "waiting", label: "Music", amount: -10, due_on, overdue: due_on <= today }));
  const year = (upcoming, rules = [rule]) => runningTotal(summarize(rules, upcoming, today), none).at(-1);
  assert.equal(year(list(61)), 41000, "What the server alone would give");
  assert.equal(JSON.stringify(completeUpcoming([rule], list(61), today, end)), JSON.stringify(list(1000)), "Nothing missing, nothing twice");
  assert.equal(year(completeUpcoming([rule], list(61), today, end)), 53000);
  const complete = list(1000);
  assert.equal(completeUpcoming([rule], complete, today, end), complete, "A full list is left alone");
  assert.equal(completeUpcoming([{ ...rule, remaining: 70 }], list(61), today, end).length, 70, "Stops at the last payment");
  assert.equal(completeUpcoming([{ ...rule, active: false }], list(61), today, end).length, 61);
}

const dated = summarize(Object.entries({ later: "2026-11-13", next: "2027-01-02", today: "2026-11-05", late: "2026-11-04", week: "2026-11-12" })
  .map(([id, next_on]) => ({ ...base, id, label: id, next_on, cadence: "yearly" })), [], "2026-11-05");
const describe = (ids) => renewalGroups(dated, ids).map(({ period, rules: group, total }) => `${period}:${group.map((rule) => rule.id).join("+")}=${total}`).join(" ");
assert.equal(describe(none), "overdue:late=999 week:today+week=1998 2026-11:later=999 2027-01:next=999", "Ordered by date, with the real charge");
assert.match(describe(new Set(["week"])), /week:today\+week=999 /);
// The Mac app's test expects the same numbers.
const named = summarize(["Netflix", "netflix", "Spotify", "iCloud+", "Adobe", "Gym", "Notion", "Domain"]
  .map((label, i) => ({ ...base, id: `0${i}`, label, active: i !== 5 })), [], "2026-11-05");
assert.equal([...colors(named, 7)].sort().map(([, index]) => index).join(), "6,0,5,4,3,1,2,2");
// Domain is purple (2), unless a logo beside it already looks purple. The logo itself takes no color from the list.
const domain = summarize(["iCloud+", "Domain"].map((label, i) => ({ ...base, id: `0${i}`, label })), [], "2026-11-05");
assert.equal([...colors(domain, 7)].join("|"), "00,4|01,2");
assert.equal([...colors(domain, 7, (rule) => (rule.label === "iCloud+" ? { lookalike: 2 } : undefined))].join("|"), "01,3");

// The Mac app's test expects the same numbers.
const day = (n) => new Date(Date.UTC(2026, 10, 9 + n)).toISOString().slice(0, 10);
const plans = [["weekly", 5, 1], ["monthly", 10, 0], ["yearly", 99, 142]].map(([cadence, amount, next]) => ({ ...base, id: cadence, label: cadence, cadence, amount: -amount, next_on: day(next) }));
const due = (id, amount, day) => ({ recurring_id: id, label: id, amount: -amount, due_on: day });
const paidYear = summarize(plans, [
  ...Array.from({ length: 55 }, (_, i) => due("weekly", 5, day(1 + 7 * i))),
  ...Array.from({ length: 13 }, (_, i) => due("monthly", 10, new Date(Date.UTC(2026, 10 + i, 9)).toISOString().slice(0, 10))),
  due("yearly", 99, "2027-03-31"),
], day(0));
const paid = runningTotal(paidYear, none);
assert.equal(paid.length, 365);
assert.equal(paid.slice(0, 9).join(), "1000,1500,1500,1500,1500,1500,1500,1500,2000");
assert.equal(paid[142] - paid[141], 9900);
assert.equal(paid.at(-1), 47900);
assert.equal(paid.at(-1), paidYear.annual, "A full year costs what the header says");
assert.equal(runningTotal(paidYear, new Set(["weekly", "yearly"])).at(-1), 12000);
assert.equal(occasionalCharges(paidYear).map((charge) => charge.day).join(), "2027-03-31");
assert.equal(chargesIn(paidYear, "2026-12", none).reduce((total, charge) => total + charge.cents, 0), 3500);
assert.equal(chargesIn(paidYear, "2026-12", weekly).map((charge) => charge.label).join(), "monthly");
assert.equal(runningTotal(summarize([], [], "2026-12-31"), none).at(-1), 0);

for (const [weights, tallest] of [[[5999, 1549, 1199, 299, 150], 280], [[90000, 10, 10], 220], [Array(18).fill(0).map((_, i) => 9900 / (i + 1)), 520], [Array(40).fill(1), 1300]]) {
  for (const width of [292, 350, 520, 740]) {
    const { frames, height } = readableMap(weights, width, 220, (_, w, h) => w >= 95 && h >= 60);
    const areas = frames.map((frame) => frame.width * frame.height);
    assert.ok(frames.every((frame) => frame.width >= 95 && frame.height >= 60), `Every tile must fit its name: ${weights.length} at ${width}`);
    assert.ok(areas.every((area, i) => !i || area <= areas[i - 1] + 0.5), "A cheaper tile must not be bigger");
    assert.ok(Math.abs(areas.reduce((a, b) => a + b, 0) - width * height) < 1);
    assert.ok(height <= tallest, `${weights.length} tiles at ${width} took ${height}`);
  }
}
assert.equal(readableMap([], 300, 220, () => true).frames.length, 0);
assert.equal(annualCost({ amount: -9.99, cadence: "monthly" }), 11988);

// A plan that ends costs only the payments left. The Mac app's test expects the same numbers.
{
  const watch = { ...base, id: "watch", amount: -53.07, remaining: 6 };
  assert.equal(costPer(watch, "year"), 31842);
  assert.equal(costPer(watch, "month"), 5307, "Still the whole payment each month");
  assert.equal(costPer({ ...watch, remaining: 24 }, "year"), 63684);
  assert.equal(costPer({ ...watch, cadence: "weekly", remaining: 2 }, "month"), 10614, "Never more than what's left");
  const ending = summarize([watch, { ...base, amount: -10 }], [], "2026-11-09");
  assert.equal(ending.annual, 43842);
  assert.equal(ending.monthly, 6307);
  assert.equal(monthlyWithout(ending, new Set(["watch"])), 1000);
}

for (const weights of [[5], [6, 6, 4, 3, 2, 2, 1], [1000, 1, 1], [5, 1, 1, 4], Array(12).fill(1)]) {
  const frames = [...treemap(weights, 347, 240)], total = weights.reduce((a, b) => a + b, 0);
  frames.forEach((a, i) => {
    assert.ok(Math.abs(a.width * a.height - 347 * 240 * weights[i] / total) < 0.5, "Tile areas must match their cost");
    assert.ok(a.x > -0.01 && a.y > -0.01 && a.x + a.width < 347.01 && a.y + a.height < 240.01, "Tiles must stay inside the map");
    for (const b of frames.slice(i + 1)) {
      const overlap = Math.max(0, Math.min(a.x + a.width, b.x + b.width) - Math.max(a.x, b.x)) * Math.max(0, Math.min(a.y + a.height, b.y + b.height) - Math.max(a.y, b.y));
      assert.ok(overlap < 0.5, "Tiles must not overlap");
    }
  });
}
assert.equal(Object.keys(membershipArgs(null, false)).length, 0);
assert.throws(() => membershipArgs(true, false), /Subscriptions update/);
assert.equal(membershipArgs(false, true).p_subscription, false);
vm.runInContext(readFileSync(new URL("../public/app/brands.js", import.meta.url), "utf8"), context);
// The same names as testLogosMatchNames on the Mac.
for (const [label, slug] of [
  ["Netflix", "netflix"],
  ["NETFLIX Premium", "netflix"],
  ["My Netflix", "netflix"],
  ["iCloud+ 200GB", "icloud"],
  ["YouTube Premium", "youtube"],
  ["YouTube Music", "youtubemusic"],
  ["Apple Music", "applemusic"],
  ["Apple TV+", "appletv"],
  ["Apple One", "apple"],
  ["Apple pie club", undefined],
  ["1Password", "1password"],
  ["Chess.com", "chessdotcom"],
  ["The New York Times", "newyorktimes"],
  ["Max", "hbomax"],
  ["Claude Max", "claude"],
  ["HBO Max", "hbomax"],
  ["Box", "box"],
  ["Box rent", undefined],
  ["Notion Plus", "notion"],
  ["X Premium", "x"],
  ["Spotifý Dúo", "spotify"],
  ["Domain (Namecheap)", "namecheap"],
  ["Uber Eats", "ubereats"],
  ["Uber One", "uber"],
  ["Proton VPN", "protonvpn"],
  ["Gym", undefined],
  ["", undefined],
  ["Domain renewal", undefined],
  ["Adobe Creative Cloud", undefined],
]) assert.equal(context.PocketBrands.named(label)?.slug, slug, `Logo for "${label}"`);
// Netflix keeps its black icon on a gray tile, apart from the many red brands.
{ const { bg, fg, tint } = context.PocketBrands.named("Netflix"); assert.deepEqual([bg, fg, tint], ["000000", "E50914", "5E5E5E"]); }
// Both apps carry the same logos: run build-brands.mjs again if only one changed.
const macLogos = new URL("../../mac/Sources/PocketCore/BrandData.swift", import.meta.url);
if (existsSync(macLogos)) {
  assert.equal([...readFileSync(macLogos, "utf8").matchAll(/slug: "([^"]+)".*path: "([^"]+)"/g)].map((m) => m[1] + m[2]).join(),
    context.PocketBrands.brands.map((brand) => brand.slug + brand.path).join());
}

console.log("Passed: subscription membership, category independence, cost equivalents, renewal dates and charges, the year's running total, savings preview, readable cost map, service logos, paused exclusion and older-server protection.");
