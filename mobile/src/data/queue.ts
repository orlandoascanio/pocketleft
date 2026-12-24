// Entries added offline go out oldest first, one send at a time, so none is added twice or lost.
export interface QueuedCall { fn: string; args: Record<string, unknown> }

interface Outbox {
  read: () => Promise<QueuedCall[]>;
  save: (calls: QueuedCall[]) => Promise<void>;
  send: (call: QueuedCall) => Promise<unknown>;
}

/** Only a verdict on the entry itself is final (bad data, or a call the server doesn't know). Outages and limits pass. */
const refused = (e: unknown) => /^(22|23|P0|PGRST[12])/.test((e as { code?: string } | null)?.code ?? "");

export function createQueue({ read, save, send }: Outbox) {
  let sending: Promise<void> | null = null;
  let last: Promise<unknown> = Promise.resolve();

  // Storage is read and written back in turn, so an entry added during a send isn't overwritten.
  function change(edit: (calls: QueuedCall[]) => QueuedCall[]): Promise<QueuedCall[]> {
    const next = last.then(async () => {
      const calls = edit(await read());
      await save(calls);
      return calls;
    });
    last = next.catch(() => undefined);
    return next;
  }

  async function sendAll() {
    for (let calls = await read(); calls.length; calls = await change((all) => all.slice(1))) {
      try {
        await send(calls[0]);
      } catch (e) {
        if (!refused(e)) throw e;
      }
    }
  }

  return {
    /** How many calls are waiting, this one included. */
    async add(call: QueuedCall) {
      return (await change((calls) => [...calls, call])).length;
    },
    flush() {
      sending ??= sendAll().finally(() => { sending = null; });
      return sending;
    },
  };
}
