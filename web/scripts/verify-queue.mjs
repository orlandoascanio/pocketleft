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

console.log("Passed: offline entries are sent once and in order, survive outages, and aren't held up by a refused one.");
