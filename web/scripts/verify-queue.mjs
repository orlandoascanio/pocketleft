import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const source = readFileSync(new URL("../public/app/queue.js", import.meta.url), "utf8");
const failure = (code) => Object.assign(new Error("failed"), { code });

// One phone: what waits on it, what reached the server, and how the server answers the next sends.
function phone(waiting, { answers = [], navigator } = {}) {
  const context = vm.createContext({ navigator });
  vm.runInContext(source, context);
  const state = { stored: JSON.stringify(waiting), arrived: [], during: null };
  state.queue = context.PocketQueue({
    read: () => JSON.parse(state.stored),
    save: (list) => { state.stored = JSON.stringify(list); },
    send: async (item) => {
      await new Promise((done) => setTimeout(done, 5));
      state.during?.();
      const answer = answers.shift();
      if (answer) throw answer;
      state.arrived.push(item);
    },
  });
  state.left = () => JSON.parse(state.stored);
  return state;
}

const oneTabAtATime = () => {
  let last = Promise.resolve();
  return { locks: { request: (_, run) => (last = last.then(run, run)) } };
};

for (const navigator of [undefined, oneTabAtATime()]) {
  const p = phone(["a", "b"], { navigator });
  await Promise.all([p.queue.flush(), p.queue.flush(), p.queue.flush()]);
  assert.deepEqual(p.arrived, ["a", "b"], "Overlapping syncs must send each entry once, in order");
  assert.deepEqual(p.left(), []);
}

for (const code of [undefined, "PGRST000", "PGRST301", "57P03", "28000"]) {
  const p = phone(["a", "b"], { answers: [null, failure(code)] });
  await assert.rejects(p.queue.flush());
  assert.deepEqual(p.left(), ["b"], `An entry must wait when the server fails with ${code}`);
  await p.queue.flush();
  assert.deepEqual(p.arrived, ["a", "b"]);
}

for (const code of ["22007", "23514", "P0001", "PGRST202"]) {
  const p = phone(["bad", "good"], { answers: [failure(code)] });
  await p.queue.flush();
  assert.deepEqual(p.arrived, ["good"], `An entry refused with ${code} must not hold up the rest`);
}

const late = phone(["a"]);
late.during = () => { late.during = null; late.queue.add("b"); };
await late.queue.flush();
assert.deepEqual(late.arrived, ["a", "b"], "An entry added while another is being sent must not be lost");
assert.deepEqual(late.left(), []);

// A new server remembers IDs and loses its first reply after saving. An older one doesn't know them.
for (const knowsIds of [true, false]) {
  const context = vm.createContext({ crypto: { getRandomValues: (b) => globalThis.crypto.getRandomValues(b) } }); // plain http
  vm.runInContext(source, context);
  const { PocketNew } = context;
  const saved = [];
  let lost = false;
  const rpc = async (_, args) => {
    if (!knowsIds && args.p_new_id) throw failure("PGRST202");
    if (!args.p_new_id || !saved.some((s) => s.p_new_id === args.p_new_id)) saved.push(args);
    if (knowsIds && !lost) { lost = true; throw new TypeError("connection lost"); }
  };
  const args = { p_label: "Coffee", p_new_id: PocketNew.id() };
  assert.match(args.p_new_id, /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/, "The ID must be a UUID");
  assert.notEqual(PocketNew.id(), PocketNew.id());
  if (knowsIds) await assert.rejects(PocketNew.send(rpc, "pocket_add", args));
  await PocketNew.send(rpc, "pocket_add", args);
  assert.deepEqual(saved.map((s) => s.p_label), ["Coffee"], knowsIds ? "A lost reply must not add the entry twice" : "An older server must still get the entry");
  await assert.rejects(PocketNew.send(async () => { throw failure("PGRST202"); }, "pocket_add", args), "A call no server knows still fails");
}

console.log("Passed: offline entries are sent once and in order, survive outages, aren't held up by a refused one, and aren't added twice after a lost reply.");
