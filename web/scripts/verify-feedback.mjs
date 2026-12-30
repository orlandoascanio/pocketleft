import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { runInNewContext } from "node:vm";
import ts from "typescript";

const output = ts.transpileModule(readFileSync(new URL("../lib/feedback.ts", import.meta.url), "utf8"), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
}).outputText;
const lib = {};
runInNewContext(output, { exports: lib, URLSearchParams });
const plain = (value) => JSON.parse(JSON.stringify(value));

// The links the apps open
assert.deepEqual(plain(lib.readSource("?app=mac&version=1.8.8&system=macOS%2026.1")), { kind: null, app: "mac", version: "1.8.8", system: "macOS 26.1" });
assert.deepEqual(plain(lib.readSource("?app=windows&version=0.1.4&system=Windows%2010.0.26100")), { kind: null, app: "windows", version: "0.1.4", system: "Windows 10.0.26100" });
assert.deepEqual(plain(lib.readSource("?app=toaster&kind=bug&version=%3Cscript%3E")), { kind: "bug", app: null, version: null, system: null });

// What the form sends
const good = { kind: "bug", message: "  It broke\0  ", email: " me@example.com ", app: "mac", version: "1.8.8", system: "macOS 26.1", locale: "en" };
assert.deepEqual(plain(lib.toRequest(good).body), {
  app_id: "pocket", note: "It broke", user_email: "me@example.com",
  metadata: { type: "bug", app: "mac", version: "1.8.8", system: "macOS 26.1", locale: "en" },
});
assert.deepEqual(plain(lib.toRequest({ ...good, email: "", app: null, version: null, system: null }).body), {
  app_id: "pocket", note: "It broke", metadata: { type: "bug", locale: "en" },
}, "anything left out isn't sent");
for (const message of ["", "   ", "\0", "x".repeat(lib.MESSAGE_LIMIT + 1)]) assert.equal(lib.toRequest({ ...good, message }).error, "message");
for (const email of ["me", "me@home", "a b@example.com"]) assert.equal(lib.toRequest({ ...good, email }).error, "email");
console.log("Passed: feedback app links, required fields and what is sent.");
