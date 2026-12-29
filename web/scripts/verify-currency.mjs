import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const context = vm.createContext({ Intl });
vm.runInContext(readFileSync(new URL("../public/app/currency.js", import.meta.url), "utf8"), context);
const { decimals, convert, rateBetween, readTable, parseRate, rateText, expressed, crosses, history, replay, reconverted } = context.PocketCurrency;
const plain = (value) => JSON.parse(JSON.stringify(value));

// The same cases as Pocket for Mac (CurrencyTests.swift), so both show the same money.
assert.equal(convert(976.67, 0.9, "EUR"), 879);
assert.equal(convert(-976.67, 0.9, "EUR"), -879);
assert.equal(convert(-0.01, 0.0001, "USD"), -0.01, "Never becomes nothing");
assert.equal(convert(0, 0.9, "EUR"), 0);
assert.equal(convert(976.67, 162.79, "JPY"), 158992, "Yen has no fractions");
assert.equal(convert(-0.001, 1, "JPY"), 0);
assert.deepEqual([decimals("EUR"), decimals("JPY")], [2, 0]);

const table = readTable({ result: "success", base_code: "USD", rates: { USD: 1, EUR: 0.8, GBP: 0.4, BAD: 0 } }, 5);
assert.equal(rateBetween(table, "EUR", "GBP"), 0.5);
assert.equal(rateBetween(table, "EUR", "USD"), 1.25);
for (const code of ["COP", "BAD"]) assert.equal(rateBetween(table, "USD", code), null);
for (const body of [null, {}, { result: "error" }, { result: "success", rates: {} }]) assert.throws(() => readTable(body, 0));

assert.equal(parseRate("0.93791"), 0.93791);
assert.equal(parseRate("0,937"), 0.937);
assert.equal(parseRate("4,100"), 4100);
assert.equal(parseRate("1.066"), 1.066);
assert.equal(parseRate("4.100,5", "es-CO"), 4100.5);
assert.equal(parseRate("4.100", "es-CO"), 4100);
assert.equal(parseRate("1,066", "es-CO"), 1.066);
for (const text of ["", "0", "abc", ".", "-1", "1e5"]) assert.equal(parseRate(text), null, `"${text}" must be refused`);
assert.equal(rateText(0.000243117), "0.000243117");
for (const locale of ["en-US", "es-CO", "de-DE", "fr-FR"]) {
  for (const rate of [0.93791, 1.066, 4100.5, 0.000243117]) assert.equal(parseRate(rateText(rate, locale), locale), rate, `${rate} in ${locale} must read back the same`);
}

// $1,000 to start and a $20 lunch, euros from June 15, dollars again a year later. Newest first, like the server sends them.
const spent = (id, occurred_on, amount, charged_amount = null, charged_currency = null) => ({ id, occurred_on, amount, charged_amount, charged_currency });
const once = { currency: "EUR", past: [{ currency: "USD", until: "2027-06-15", rate: 0.9 }] };
const txs = [spent("metro", "2027-06-16", -9), spent("lunch", "2027-04-10", -18, -20, "USD"), spent("start", "2027-04-01", 900, 1000, "USD")];
const april = expressed(txs, once.currency, once.past, "2027-04-30");
assert.equal(april.currency, "USD");
assert.deepEqual(plain(april.txs.map((t) => t.amount)), [-10, -20, 1000], "Euros count in dollars when looking from back then");
assert.equal(expressed(txs, once.currency, once.past, "2027-06-14").currency, "USD");
assert.equal(expressed(txs, once.currency, once.past, "2027-06-15").currency, "EUR");
assert.deepEqual(plain([...history(txs, once.currency, once.past)]), [
  ["start", { amount: 1000, left: 1000, currency: "USD" }], ["lunch", { amount: -20, left: 980, currency: "USD" }],
  ["metro", { amount: -9, left: 873, currency: "EUR" }],
]);
assert.deepEqual(plain([...history(txs, "EUR", [])].map(([, line]) => line.left)), [900, 882, 873]);

const past = [...once.past, { currency: "EUR", until: "2028-06-15", rate: 1.2 }];
const back = [spent("metro", "2027-06-16", -10.8, -9, "EUR"), spent("lunch", "2027-04-10", -20), spent("start", "2027-04-01", 1000)];
const lines = history(back, "USD", past);
assert.deepEqual(plain(["start", "lunch", "metro"].map((id) => lines.get(id))), [
  { amount: 1000, left: 1000, currency: "USD" }, { amount: -20, left: 980, currency: "USD" }, { amount: -9, left: 807.66, currency: "EUR" },
]);
assert.equal(history(back, "USD", [{ currency: "USD", until: "2027-06-15", rate: 0.9 }, { currency: "EUR", until: "2027-06-15", rate: 1.1 }]).size, 3, "Two switches on one day");

assert.deepEqual([["2027-04-01", "2027-04-30"], ["2027-06-01", "2027-06-30"], ["2027-07-01", "2027-07-31"], [null, "2027-07-31"]]
  .map(([from, to]) => crosses(once.past, from, to)), [false, true, false, true]);
assert.equal(crosses([], null, "2027-07-31"), false);

// Offline entries sent after a switch become what the switch would have made of them.
const lunch = { p_amount: -20, p_label: "Lunch", p_on: "2027-06-14" };
assert.deepEqual(plain(replay(lunch, "USD", "EUR", once.past)), { ...lunch, p_amount: -18, p_charged_amount: -20, p_charged_currency: "USD" });
assert.deepEqual(plain(replay({ ...lunch, p_charged_amount: -15, p_charged_currency: "GBP" }, "USD", "EUR", once.past)),
  { ...lunch, p_amount: -18, p_charged_amount: -15, p_charged_currency: "GBP" });
assert.deepEqual(plain(replay({ ...lunch, p_charged_amount: -19, p_charged_currency: "EUR", p_charged_fixed: true }, "USD", "EUR", once.past)), { ...lunch, p_amount: -19 });
assert.deepEqual(plain(replay({ p_label: "Coffee", p_sign: -1, p_amount: 5 }, "USD", "EUR", once.past)), { p_label: "Coffee", p_sign: -1, p_amount: 4.5 });
assert.equal(replay(lunch, "EUR", "EUR", once.past), lunch);
assert.equal(replay(lunch, "USD", "EUR", []), lunch, "A corrected currency converts nothing");

const netflix = { id: "netflix", amount: -9, charged_amount: -10, charged_currency: "USD", charged_fixed: false };
assert.deepEqual(plain(reconverted([netflix, { ...netflix, charged_fixed: true }, { ...netflix, amount: -8 }, { amount: -5 }], table, "EUR")), [{ rule: netflix, amount: -8 }]);

console.log("Passed: conversions, exchange rates, past months in their own currency and offline entries across a switch.");
