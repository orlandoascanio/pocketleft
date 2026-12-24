import { store } from "../store";
import { DEFAULT_SERVER } from "../server";
import { KEYS } from "../storage";

const mockItems = new Map<string, string>();
jest.mock("@react-native-async-storage/async-storage", () => ({
  getItem: async (k: string) => mockItems.get(k) ?? null,
  setItem: async (k: string, v: string) => { mockItems.set(k, v); },
  removeItem: async (k: string) => { mockItems.delete(k); },
}));
jest.mock("expo-secure-store", () => ({}));
jest.mock("react-native", () => ({ Platform: { OS: "web" } }));
jest.mock("expo-crypto", () => ({ randomUUID: () => "id" }));
jest.mock("expo-device", () => ({}));
jest.mock("expo-localization", () => ({ getLocales: () => [] }));
jest.mock("../ledgerFile", () => ({ readLedger: async () => null, writeLedger: async () => {} }));

const KEY = "a-key-of-sixteen-or-more";
const OTHER = { url: "https://other.example.com", key: "sb_publishable_other" };
let added: string[] = [];
let answer: "ok" | "offline" | "removed" = "ok";

beforeEach(async () => {
  added = [];
  answer = "ok";
  globalThis.fetch = (async (url: string, init: { body: string }) => {
    if (answer === "offline") throw new TypeError("offline");
    const removed = answer === "removed";
    if (!removed && url.endsWith("pocket_add")) added.push(JSON.parse(init.body).p_label);
    const body = removed ? { code: "28000", message: "invalid key" } : { transactions: [], recurring: [], upcoming: [], presets: [] };
    return { ok: !removed, status: removed ? 403 : 200, json: async () => body, text: async () => JSON.stringify(body) };
  }) as unknown as typeof fetch;
  await store.connectWithKey(DEFAULT_SERVER, KEY);
  answer = "offline";
  await store.addEntry({ cents: -450, label: "Coffee", day: "2026-12-24" });
  answer = "removed";
  await store.refresh();
  expect(store.get().mode).toBe("local");
  answer = "ok";
});
afterEach(() => store.disconnect());

test("an entry waiting when the phone was locked out goes out after pairing again", async () => {
  await store.connectWithKey(DEFAULT_SERVER, KEY);
  expect(added).toEqual(["Coffee"]);
  expect(mockItems.has(KEYS.queue)).toBe(false);
});

test("it isn't sent to a different server", async () => {
  await store.connectWithKey(OTHER, KEY);
  expect(added).toEqual([]);
});
