"use strict";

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
