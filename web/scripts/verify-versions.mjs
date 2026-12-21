import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { runInNewContext } from "node:vm";
import ts from "typescript";

const read = (relative) => readFileSync(new URL(relative, import.meta.url), "utf8");

function loadTs(relative, dependencies = {}) {
  const output = ts.transpileModule(read(relative), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText;
  const module = { exports: {} };
  runInNewContext(output, {
    module,
    exports: module.exports,
    require: (name) => dependencies[name],
  });
  return module.exports;
}

const site = loadTs("../lib/site.ts");
const releases = loadTs("../lib/releases.ts", { "./locale": {} });

assert.equal(site.VERSION, releases.RELEASES[0].version, "site.ts VERSION must match the latest Mac release in releases.ts");
assert.equal(site.RELEASE_URL, releases.RELEASES[0].source, "site.ts RELEASE_URL must match the latest Mac release source");
assert.equal(site.WINDOWS_VERSION, releases.WINDOWS_RELEASES[0].version, "site.ts WINDOWS_VERSION must match the latest Windows release in releases.ts");

const setupTag = site.WINDOWS_SETUP_URL.match(/\/releases\/download\/([^/]+)\//)?.[1];
const releaseTag = releases.WINDOWS_RELEASES[0].source.match(/\/releases\/tag\/([^/]+)$/)?.[1];
assert.ok(setupTag, "WINDOWS_SETUP_URL must point to a GitHub release tag");
assert.equal(setupTag, releaseTag, "site.ts WINDOWS_SETUP_URL tag must match the latest Windows release tag in releases.ts");

const appJsVersion = read("../public/app/app.js").match(/const APP_VERSION = "([^"]+)";/)?.[1];
const versionJson = JSON.parse(read("../public/app/version.json")).version;
const htmlVersions = [...read("../public/app/index.html").matchAll(/\?v=([^"&]+)/g)].map((m) => m[1]);
assert.ok(appJsVersion, "APP_VERSION must be declared in public/app/app.js");
assert.equal(appJsVersion, versionJson, "public/app/app.js APP_VERSION must match version.json");
assert.ok(htmlVersions.length >= 3, "public/app/index.html must version its CSS and script assets");
for (const v of htmlVersions) {
  assert.equal(v, appJsVersion, `public/app/index.html asset version ?v=${v} must match APP_VERSION (${appJsVersion})`);
}

const csprojUrl = new URL("../../windows/Pocket.Windows.csproj", import.meta.url);
const nsiUrl = new URL("../../windows/PocketSetup.nsi", import.meta.url);
if (existsSync(csprojUrl) && existsSync(nsiUrl)) {
  const csprojVersion = readFileSync(csprojUrl, "utf8").match(/<Version>([^<]+)<\/Version>/)?.[1];
  const nsiVersion = readFileSync(nsiUrl, "utf8").match(/!define SETUP_VERSION "([^"]+)"/)?.[1];
  assert.ok(csprojVersion && nsiVersion, "Windows project and installer must declare versions");
  assert.equal(csprojVersion, nsiVersion, "windows/Pocket.Windows.csproj Version must match PocketSetup.nsi SETUP_VERSION");
}

console.log("Passed: website release metadata, browser app asset versions, and Windows setup versions.");
