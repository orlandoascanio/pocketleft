// Saving replaces the ledger in one go: it's never missing, and two saves at once don't lose anything.
import type { Ledger } from "../../core/models";
import { readLedger, writeLedger } from "../ledgerFile";

const mockDisk = new Map<string, string>();
jest.mock("react-native", () => ({ Platform: { OS: "ios" } }));
jest.mock("../storage", () => ({ KEYS: {}, getItem: async () => null, setItem: async () => {} }));
jest.mock("expo-file-system", () => {
  const later = (run: () => void) => new Promise<void>((done, fail) => setTimeout(() => { try { run(); done(); } catch (e) { fail(e); } }, 1));
  class File {
    path: string;
    constructor(dir: { path: string }, name: string) { this.path = `${dir.path}/${name}`; }
    get name() { return this.path.split("/").pop()!; }
    get exists() { return mockDisk.has(this.path); }
    create() { mockDisk.set(this.path, ""); }
    delete() { mockDisk.delete(this.path); }
    async text() { return mockDisk.get(this.path)!; }
    writeSync(text: string) { mockDisk.set(this.path, text); }
    copySync(to: File, o?: { overwrite?: boolean }) {
      if (!this.exists) throw new Error("missing");
      if (to.exists && !o?.overwrite) throw new Error("exists");
      mockDisk.set(to.path, mockDisk.get(this.path)!);
    }
    moveSync(to: File, o?: { overwrite?: boolean }) { this.copySync(to, o); this.delete(); }
    // As in SDK 58: these finish later.
    write(text: string) { return later(() => this.writeSync(text)); }
    copy(to: File, o?: { overwrite?: boolean }) { return later(() => this.copySync(to, o)); }
    move(to: File, o?: { overwrite?: boolean }) { return later(() => this.moveSync(to, o)); }
  }
  class Directory {
    path: string;
    exists = true;
    constructor(parent: { path: string }, name: string) { this.path = `${parent.path}/${name}`; }
    list() { return [...mockDisk.keys()].filter((k) => k.startsWith(this.path + "/")).map((k) => new File(this, k.slice(this.path.length + 1))); }
  }
  return { File, Directory, Paths: { document: { path: "docs" }, cache: { path: "cache" } } };
});

const ledger = (...labels: string[]): Ledger => ({
  version: 1, currency: "USD", rules: [], presets: [],
  entries: labels.map((label, i) => ({ id: `${i}`, cents: -100, label, day: "2026-12-26", created: "2026-12-26T12:00:00Z" })),
});
const labels = async () => (await readLedger())?.entries.map((e) => e.label);

beforeEach(() => mockDisk.clear());

test("the new ledger is in place as soon as saving finishes", async () => {
  await writeLedger(ledger("One"), "2026-12-26");
  expect(await labels()).toEqual(["One"]);
  await writeLedger(ledger("One", "Two"), "2026-12-26");
  expect(await labels()).toEqual(["One", "Two"]);
  expect([...mockDisk.keys()].some((k) => k.endsWith(".tmp"))).toBe(false);
});

test("two saves at once keep the last one", async () => {
  await writeLedger(ledger("One"), "2026-12-26");
  await Promise.all([writeLedger(ledger("One", "Two"), "2026-12-26"), writeLedger(ledger("One", "Two", "Three"), "2026-12-26")]);
  expect(await labels()).toEqual(["One", "Two", "Three"]);
});

test("the day's backup is what was there before", async () => {
  await writeLedger(ledger("One"), "2026-12-26");
  await writeLedger(ledger("Two"), "2026-12-26");
  expect(JSON.parse(mockDisk.get("docs/Pocket/Backups/ledger-2026-12-26.json")!).entries[0].label).toBe("One");
});
