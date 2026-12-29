"use strict";

// One ledger, more than one currency, by the same rules as Pocket for Mac (Currency.swift) and the server.
// `amount` is always in the ledger's own currency, so totals add up. What was paid or billed in another one is in charged_*.
// `past` is what the ledger used before: [{ currency, until, rate }], oldest first. The day it switched counts in the next one.
globalThis.PocketCurrency = (() => {
  const cents = (amount) => Math.round(Number(amount) * 100);
  // Decimals kept when converting: 0 for yen, 2 for the rest.
  const decimals = (code) => (new Intl.NumberFormat("en-US", { style: "currency", currency: code }).resolvedOptions().maximumFractionDigits ? 2 : 0);

  // Never rounds something down to nothing.
  function convert(amount, rate, to) {
    const value = cents(amount), step = decimals(to) ? 1 : 100;
    if (!value) return 0;
    return Math.sign(value) * Math.max(1, Math.round(Math.abs(value) * rate / step)) * step / 100;
  }

  // `table` is what one unit of `base` is worth in every other currency.
  function rateBetween(table, from, to) {
    if (from === to) return 1;
    const worth = (code) => (code === table?.base ? 1 : table?.rates[code]);
    const rate = worth(to) / worth(from);
    return Number.isFinite(rate) && rate > 0 ? rate : null;
  }

  function readTable(body, at) {
    const rates = Object.fromEntries(Object.entries(body?.rates || {}).filter(([, rate]) => Number.isFinite(rate) && rate > 0));
    if (body?.result !== "success" || !Object.keys(rates).length) throw new Error("No exchange rates");
    return { base: body.base_code, rates, at };
  }

  // An exchange rate someone typed: "0.92", "0,92" or "4,100.50". `locale` settles whether "1,066" is a thousand.
  function parseRate(raw, locale = "en-US") {
    let s = String(raw).replace(/\s/g, "");
    const marks = s.match(/[.,]/g) || [];
    if (new Set(marks).size > 1) {
      const decimal = s.lastIndexOf(".") > s.lastIndexOf(",") ? "." : ",";
      s = s.replaceAll(decimal === "." ? "," : ".", "");
    } else if (marks.length > 1) {
      s = s.replaceAll(marks[0], "");
    } else if (marks.length) {
      const group = new Intl.NumberFormat(locale).formatToParts(1234567).find((part) => part.type === "group")?.value;
      if (marks[0] === group && /^[1-9]\d*[.,]\d{3}$/.test(s)) s = s.replace(marks[0], "");
    }
    s = s.replace(",", ".");
    const rate = /^(\d+\.?\d*|\.\d+)$/.test(s) ? Number(s) : NaN;
    return Number.isFinite(rate) && rate > 0 ? rate : null;
  }

  // Six meaningful digits, without grouping: "0.93791", "4100.5".
  const rateText = (rate, locale = "en-US") =>
    new Intl.NumberFormat(locale, { maximumSignificantDigits: 6, useGrouping: false, numberingSystem: "latn" }).format(rate);

  // Every entry counted in the currency the ledger used on `day`, for looking back at that time.
  function expressed(txs, currency, past, day) {
    const index = past.findIndex((p) => day < p.until);
    if (index < 0) return { txs, currency, past };
    const target = past[index].currency, rate = past.slice(index).reduce((product, p) => product * p.rate, 1);
    return {
      currency: target, past: past.slice(0, index),
      txs: txs.map((t) => (t.charged_currency === target ? { ...t, amount: Number(t.charged_amount), charged_amount: null, charged_currency: null }
        : currency === target ? t : { ...t, amount: convert(t.amount, 1 / rate, target) })),
    };
  }

  // Whether a stretch of days has a switch in it. Without days, all time.
  const crosses = (past, from, to) => past.some((p) => !from || (from < p.until && to >= p.until));

  // What each entry counts for and what was left after it, in the currency of its day. `txs` come newest first.
  function history(txs, currency, past) {
    const lines = new Map();
    const add = (view, from, until) => {
      let left = 0;
      for (let i = view.txs.length - 1; i >= 0; i--) {
        const t = view.txs[i];
        if (until && t.occurred_on >= until) break;
        left += cents(t.amount);
        if (!from || t.occurred_on >= from) lines.set(t.id, { amount: Number(t.amount), left: left / 100, currency: view.currency });
      }
    };
    let from = null;
    for (const p of past) {
      add(expressed(txs, currency, past, dayBefore(p.until)), from, p.until);
      from = p.until;
    }
    add({ txs, currency }, from, null);
    return lines;
  }
  const dayBefore = (iso) => new Date(Date.parse(iso + "T00:00:00Z") - 86400000).toISOString().slice(0, 10);

  // An entry made offline in `from`, sent once the ledger is in `to`. It becomes what the switch would have made of it.
  function replay(args, from, to, past) {
    const index = past.map((p) => p.currency).lastIndexOf(from);
    // Only renamed, not switched: the numbers still mean the same.
    if (from === to || index < 0 || args.p_amount == null) return args;
    if (args.p_charged_currency === to) {
      const { p_charged_amount, p_charged_currency, p_charged_fixed, ...rest } = args;
      return { ...rest, p_amount: p_charged_amount };
    }
    const rate = past.slice(index).reduce((product, p) => product * p.rate, 1);
    const sent = { ...args, p_amount: convert(args.p_amount, rate, to) };
    // Quick-add buttons are only converted.
    if (!("p_sign" in args)) { sent.p_charged_amount = args.p_charged_amount ?? args.p_amount; sent.p_charged_currency = args.p_charged_currency ?? from; }
    return sent;
  }

  // Repeating payments whose converted amount a new table changes.
  const reconverted = (rules, table, currency) => rules.flatMap((rule) => {
    const rate = rule.charged_currency && !rule.charged_fixed ? rateBetween(table, rule.charged_currency, currency) : null;
    const amount = rate ? convert(rule.charged_amount, rate, currency) : null;
    return amount === null || cents(amount) === cents(rule.amount) ? [] : [{ rule, amount }];
  });

  return { decimals, convert, rateBetween, readTable, parseRate, rateText, expressed, crosses, history, replay, reconverted };
})();
