"use strict";

// The same rules as Pocket for Mac: "9.99", "9,99", "$1,234.50" and "1.234,50" all work, anything unclear is refused.
globalThis.PocketMoney = (() => {
  const isGrouped = (text, separator) => {
    const [first, ...rest] = text.split(separator);
    return /^\d{1,3}$/.test(first) && rest.every((part) => /^\d{3}$/.test(part));
  };

  function parse(raw) {
    const s = String(raw).replace(/\s/g, "").replace(/^[+\-−]?\p{Sc}?[+\-−]?/u, "").replace(/\p{Sc}$/u, "");
    if (!/^[\d.,]*\d[\d.,]*$/.test(s)) return null;
    const decimal = Math.max(s.lastIndexOf("."), s.lastIndexOf(","));
    let whole = s, fraction = "";
    if (decimal >= 0) {
      const separator = s[decimal], other = separator === "." ? "," : ".";
      if (s.includes(other)) {
        whole = s.slice(0, decimal);
        fraction = s.slice(decimal + 1);
        if (!isGrouped(whole, other) || !/^\d{1,2}$/.test(fraction)) return null;
        whole = whole.replaceAll(other, "");
      } else if (s.indexOf(separator) === decimal && s.length - decimal <= 3) {
        whole = s.slice(0, decimal) || "0";
        fraction = s.slice(decimal + 1);
      } else {
        if (!isGrouped(s, separator)) return null;
        whole = s.replaceAll(separator, "");
      }
    }
    const cents = Number(whole) * 100 + Number(fraction.padEnd(2, "0"));
    return cents > 0 && cents < 100_000_000_000 ? cents / 100 : null;
  }

  return { parse };
})();
