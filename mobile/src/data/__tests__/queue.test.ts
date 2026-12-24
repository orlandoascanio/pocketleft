import { createQueue, type QueuedCall } from "../queue";

const call = (label: string): QueuedCall => ({ fn: "pocket_add", args: { p_label: label } });
const labels = (calls: QueuedCall[]) => calls.map((c) => c.args.p_label);
const failure = (code?: string) => Object.assign(new Error("failed"), { code });
const pause = () => new Promise((done) => setTimeout(done, 2));

function phone(waiting: string[], answers: (Error | null)[] = []) {
  let stored = waiting.map(call);
  const arrived: QueuedCall[] = [];
  const queue = createQueue({
    read: async () => { await pause(); return stored; },
    save: async (calls) => { await pause(); stored = calls; },
    send: async (c) => {
      await pause();
      const answer = answers.shift();
      if (answer) throw answer;
      arrived.push(c);
    },
  });
  return { queue, arrived: () => labels(arrived), left: () => labels(stored) };
}

test("overlapping syncs send each entry once, in order", async () => {
  const p = phone(["a", "b"]);
  await Promise.all([p.queue.flush(), p.queue.flush(), p.queue.flush()]);
  expect(p.arrived()).toEqual(["a", "b"]);
  expect(p.left()).toEqual([]);
});

test("an entry waits out an outage", async () => {
  for (const code of [undefined, "PGRST000", "57P03", "28000"]) {
    const p = phone(["a", "b"], [null, failure(code)]);
    await expect(p.queue.flush()).rejects.toThrow("failed");
    expect(p.left()).toEqual(["b"]);
    await p.queue.flush();
    expect(p.arrived()).toEqual(["a", "b"]);
  }
});

test("a refused entry doesn't hold up the rest", async () => {
  for (const code of ["22007", "23514", "P0001", "PGRST202"]) {
    const p = phone(["bad", "good"], [failure(code)]);
    await p.queue.flush();
    expect(p.arrived()).toEqual(["good"]);
    expect(p.left()).toEqual([]);
  }
});

test("entries added during a send are kept and sent", async () => {
  const p = phone(["a"]);
  const flush = p.queue.flush();
  await Promise.all([p.queue.add(call("b")), p.queue.add(call("c"))]);
  await flush;
  await p.queue.flush();
  expect(p.arrived()).toEqual(["a", "b", "c"]);
  expect(p.left()).toEqual([]);
});
