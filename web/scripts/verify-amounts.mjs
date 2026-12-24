import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const context = vm.createContext({});
vm.runInContext(readFileSync(new URL("../public/app/money.js", import.meta.url), "utf8"), context);
const { parse } = context.PocketMoney;

// Typed amounts must mean the same thing here as in Pocket for Mac (Money.parse) and the phone app (parseMoney).
const amounts = {
  "9.99": 9.99, "9,99": 9.99, "12.5": 12.5, "5.": 5, ".05": 0.05, "750": 750, " $ 20 ": 20, "20 €": 20, "+12.50": 12.5, "-$5": 5,
  "1,234": 1234, "1.234": 1234, "10,000": 10000, "$1,234.50": 1234.5, "1.234,50": 1234.5, "1 234,50": 1234.5,
  "1,234,567.89": 1234567.89, "1.234.567,89": 1234567.89, "999999999.99": 999999999.99,
};
for (const [text, value] of Object.entries(amounts)) assert.equal(parse(text), value, text);
for (const text of ["", "0", "0.00", "abc", "12abc", ".", "1,23,456", "1,2345", "1.234,567", "1,234.5678", "1.2.3", "1e5", "1000000000"]) {
  assert.equal(parse(text), null, `"${text}" must be refused`);
}
console.log("Passed: typed amounts, grouping, decimal commas, currency symbols and refused text.");
