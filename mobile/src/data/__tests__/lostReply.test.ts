import { store } from "../store";
import { DEFAULT_SERVER } from "../server";
import { KEYS } from "../storage";

const mockItems = new Map<string, string>();
let mockIds = 0;
jest.mock("@react-native-async-storage/async-storage", () => ({
  getItem: async (k: string) => mockItems.get(k) ?? null,
  setItem: async (k: string, v: string) => { mockItems.set(k, v); },
  removeItem: async (k: string) => { mockItems.delete(k); },
}));
jest.mock("expo-secure-store", () => ({}));
jest.mock("react-native", () => ({ Platform: { OS: "web" } }));
jest.mock("expo-crypto", () => ({ randomUUID: () => `id-${++mockIds}` }));
jest.mock("expo-device", () => ({}));
jest.mock("expo-localization", () => ({ getLocales: () => [] }));
jest.mock("../ledgerFile", () => ({ readLedger: async () => null, writeLedger: async () => {} }));

type Args = { p_label: string; p_new_id?: string };
let saved: Args[] = [];
let reply: "ok" | "lost" | "cut off" = "ok";
let knowsIds = true;

// A server that saves what's new once per ID, even when the phone never hears back.
beforeEach(async () => {
  saved = [];
  reply = "ok";
  knowsIds = true;
  globalThis.fetch = (async (url: string, init: { body: string }) => {
    const fn = url.split("/").pop();
    const args = JSON.parse(init.body) as Args;
    const answer = (status: number, body: unknown) => ({ ok: status < 400, status, json: async () => body });
    if (fn === "pocket_state") return answer(200, { transactions: [], recurring: [], upcoming: [], presets: [] });
    if (!knowsIds && args.p_new_id) return answer(404, { code: "PGRST202", message: "Could not find the function" });
    if (!args.p_new_id || !saved.some((s) => s.p_new_id === args.p_new_id)) saved.push(args);
    if (reply === "lost") throw new TypeError("connection lost");
    if (reply === "cut off") return { ok: true, status: 200, json: async () => { throw new TypeError("network error"); } };
    return answer(200, { id: args.p_new_id ?? "server-id" });
  }) as unknown as typeof fetch;
  await store.connectWithKey(DEFAULT_SERVER, "a-key-of-sixteen-or-more");
});
afterEach(() => store.disconnect());

const coffee = { cents: -450, label: "Coffee", day: "2026-12-29" };
const labels = () => saved.map((s) => s.p_label);

for (const kind of ["lost", "cut off"] as const) {
  test(`what's new is saved once when the reply is ${kind}`, async () => {
    reply = kind;
    expect(await store.addEntry(coffee)).toBeNull();
    await store.addRule({ cents: -1000, label: "Gym", cadence: "monthly", day: "2027-01-01", auto: true });
    await store.savePreset({ label: "Tea", cents: 300, sign: -1 });
    expect(labels()).toEqual(["Coffee", "Gym", "Tea"]);
    reply = "ok";
    await store.refresh();
    expect(labels()).toEqual(["Coffee", "Gym", "Tea"]);
    expect(mockItems.has(KEYS.queue)).toBe(false);
  });
}

test("two equal coffees are two entries", async () => {
  await store.addEntry(coffee);
  await store.addEntry(coffee);
  expect(labels()).toEqual(["Coffee", "Coffee"]);
});

test("an older server still gets the entry, without the ID", async () => {
  knowsIds = false;
  expect(await store.addEntry(coffee)).toBe("server-id");
  expect(saved.map((s) => s.p_new_id)).toEqual([undefined]);
});
