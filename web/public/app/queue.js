"use strict";

// What's new carries an ID made here. If the reply gets lost, sending it again doesn't add it twice.
globalThis.PocketNew = {
  id() {
    if (globalThis.crypto.randomUUID) return crypto.randomUUID(); // missing on plain http
    const b = crypto.getRandomValues(new Uint8Array(16));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    return [...b].map((x, i) => ([4, 6, 8, 10].includes(i) ? "-" : "") + x.toString(16).padStart(2, "0")).join("");
  },
  // An older server doesn't know the ID and saves nothing, so there it goes out without one.
  async send(rpc, fn, args) {
    try { return await rpc(fn, args); }
    catch (e) {
      if (e.code !== "PGRST202" || !args.p_new_id) throw e;
      const { p_new_id, ...rest } = args;
      return rpc(fn, rest);
    }
  },
};

// Entries added offline go out oldest first, one send at a time (across open tabs too), so none is added twice.
globalThis.PocketQueue = ({ read, save, send }) => {
  let sending = null;
  // Only a verdict on the entry itself is final (bad data, or a call the server doesn't know). Outages and limits pass.
  const refused = (e) => /^(22|23|P0|PGRST[12])/.test(e.code || "");

  async function sendAll() {
    for (let list = read(); list.length; list = read()) {
      try { await send(list[0]); }
      catch (e) { if (!refused(e)) throw e; }
      save(read().slice(1)); // read again: another entry may have been added meanwhile
    }
  }

  return {
    add(item) { save([...read(), item]); },
    flush() {
      if (!read().length) return Promise.resolve();
      const locks = globalThis.navigator?.locks; // missing on plain http
      sending ??= (locks ? locks.request("pocket.queue", sendAll) : sendAll()).finally(() => { sending = null; });
      return sending;
    },
  };
};
