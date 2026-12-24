import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const read = (relative) => readFileSync(new URL(relative, import.meta.url), "utf8");
const scripts = [...read("../public/app/index.html").matchAll(/<script src="([^"?]+)/g)].map((m) => m[1]);

// A stand-in for the page: every property and call returns another stand-in, so only the script's own mistakes throw.
function standIn(known = {}) {
  return new Proxy(function () {}, {
    get: (_, name) => {
      if (name in known) return known[name];
      if (name === Symbol.toPrimitive) return () => "";
      if (name === Symbol.iterator) return function* () {};
      if (name === "then") return undefined;
      return standIn();
    },
    set: (_, name, value) => { known[name] = value; return true; },
    apply: () => standIn(),
    construct: () => standIn(),
  });
}

function start({ standalone, search }) {
  const stored = new Map();
  const context = vm.createContext({
    navigator: standIn({ standalone, userAgent: "iPhone", maxTouchPoints: 5, onLine: true, locks: undefined }),
    location: { search, hash: "", pathname: "/app/" },
    localStorage: { getItem: (k) => stored.get(k) ?? null, setItem: (k, v) => stored.set(k, v), removeItem: (k) => stored.delete(k) },
    matchMedia: () => standIn({ matches: standalone }),
    fetch: () => new Promise(() => {}),
    setInterval: () => 0, setTimeout: () => 0, clearInterval() {}, clearTimeout() {}, requestAnimationFrame: () => 0,
    addEventListener() {}, URL, URLSearchParams,
    document: standIn(), history: standIn(), sessionStorage: standIn(),
    ResizeObserver: standIn(), IntersectionObserver: standIn(),
  });
  context.window = context;
  for (const file of scripts) vm.runInContext(read(`../public/app/${file}`), context, { filename: file });
}

for (const standalone of [false, true]) {
  for (const search of ["", "?add"]) {
    assert.doesNotThrow(() => start({ standalone, search }), `The browser app must start ${standalone ? "from the home screen" : "in a tab"} at /app/${search}`);
  }
}
console.log("Passed: the browser app starts in a tab, from the home screen and from the Add spending shortcut.");
