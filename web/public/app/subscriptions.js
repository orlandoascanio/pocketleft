"use strict";

// The same schedules as Plan; this view never creates a second charge.
globalThis.PocketSubscriptions = (() => {
  const perYear = { weekly: 52, biweekly: 26, monthly: 12, quarterly: 4, yearly: 1 };
  const isSubscription = (rule) => Number(rule.amount) < 0 && !rule.once && rule.remaining !== 0
    && (rule.subscription ?? (rule.category === "subscriptions"));
  const spentCents = (item) => Math.round(-Number(item.amount) * 100);
  // The coming year at today's price, so weekly and yearly plans compare. One that ends sooner costs only the payments left.
  const annualCost = (rule) => spentCents(rule) * Math.min(perYear[rule.cadence] ?? 0, rule.remaining ?? Infinity);
  // A month's share while it's still being paid, not a twelfth of the year: 6 payments of $50 are $50 a month.
  // Not rounded, so totals don't add up rounding errors.
  const monthlyShare = (rule) => Math.min(spentCents(rule) * (perYear[rule.cadence] ?? 0) / 12, annualCost(rule));
  const costPer = (rule, period) => (period === "month" ? Math.round(monthlyShare(rule)) : annualCost(rule));
  const sum = (items, value) => items.reduce((total, item) => total + value(item), 0);

  const addDays = (iso, days) => new Date(Date.parse(iso + "T00:00:00Z") + days * 86400000).toISOString().slice(0, 10);

  // The server lists 61 payments of a rule at most, starting with the ones still waiting to be confirmed. When many of
  // those are waiting, a weekly rule runs out before `end`: this adds the rest.
  function completeUpcoming(rules, upcoming, today, end) {
    const added = [];
    for (const rule of rules) {
      const step = { weekly: 7, biweekly: 14 }[rule.cadence];
      if (!step || !rule.active) continue;
      const listed = upcoming.filter((item) => item.recurring_id === rule.id);
      if (!listed.length) continue;
      const last = listed.reduce((latest, item) => (item.due_on > latest.due_on ? item : latest));
      let day = addDays(last.due_on, step);
      for (let count = listed.length; day <= end && (rule.remaining == null || count < rule.remaining); count += 1) {
        added.push({ ...last, due_on: day, overdue: day <= today });
        day = addDays(day, step);
      }
    }
    return added.length ? [...upcoming, ...added].sort((a, b) => a.due_on.localeCompare(b.due_on) || a.label.localeCompare(b.label)) : upcoming;
  }

  // `upcoming` must reach the end of the same month next year.
  function summarize(rules, upcoming, today) {
    const subscriptions = rules.filter(isSubscription);
    const active = subscriptions.filter((rule) => rule.active).sort((a, b) => a.next_on.localeCompare(b.next_on) || a.label.localeCompare(b.label));
    const ids = new Set(active.map((rule) => rule.id));
    const charges = upcoming.filter((item) => ids.has(item.recurring_id) && item.due_on >= today)
      .map((item) => ({ rule: item.recurring_id, label: item.label, category: item.category, day: item.due_on, cents: spentCents(item) }))
      .sort((a, b) => a.day.localeCompare(b.day) || a.label.localeCompare(b.label));
    const annual = sum(active, annualCost);
    return {
      today, active, charges, annual, monthly: Math.round(sum(active, monthlyShare)),
      paused: subscriptions.filter((rule) => !rule.active),
      byCost: [...active].sort((a, b) => annualCost(b) - annualCost(a) || a.label.localeCompare(b.label)),
      other: rules.filter((rule) => Number(rule.amount) < 0 && !rule.once && rule.remaining !== 0 && !isSubscription(rule)),
    };
  }

  const annualWithout = (summary, ids) => sum(summary.active.filter((rule) => !ids.has(rule.id)), annualCost);
  const monthlyWithout = (summary, ids) => Math.round(sum(summary.active.filter((rule) => !ids.has(rule.id)), monthlyShare));

  // What will have been paid by the end of each of the next 365 days, today first.
  function runningTotal(summary, ids) {
    const totals = Array(365).fill(0), start = Date.parse(summary.today + "T00:00:00Z");
    for (const charge of summary.charges) {
      const index = Math.round((Date.parse(charge.day + "T00:00:00Z") - start) / 86400000);
      if (index < totals.length && !ids.has(charge.rule)) totals[index] += charge.cents;
    }
    for (let i = 1; i < totals.length; i++) totals[i] += totals[i - 1];
    return totals;
  }

  const chargesIn = (summary, month, ids) => summary.charges.filter((charge) => charge.day.startsWith(month) && !ids.has(charge.rule));

  // Yearly and quarterly charges: the ones easy to forget.
  function occasionalCharges(summary) {
    const ids = new Set(summary.active.filter((rule) => perYear[rule.cadence] < 12).map((rule) => rule.id));
    return summary.charges.filter((charge) => ids.has(charge.rule));
  }

  // A color index for every subscription, so each one can be told apart. The name picks it, which keeps it the same
  // on every device; when that's taken, the next free one. Colors repeat only once all of them are in use.
  // A subscription with a logo has its own color, so it gets none here, and the one it looks like is left alone.
  function colors({ active, paused }, count, brandOf = () => undefined) {
    const result = new Map(), rules = [...active, ...paused];
    const used = new Set(rules.map((rule) => brandOf(rule)?.lookalike ?? -1).filter((index) => index >= 0 && index < count));
    if (used.size === count) used.clear();
    for (const rule of rules.filter((rule) => !brandOf(rule)).sort((a, b) => (a.id.toLowerCase() < b.id.toLowerCase() ? -1 : 1))) {
      let index = sum([...rule.label.toLowerCase()], (letter) => letter.codePointAt(0)) % count;
      while (used.has(index)) index = (index + 1) % count;
      result.set(rule.id, index);
      used.add(index);
      if (used.size === count) used.clear();
    }
    return result;
  }

  // Every charge in the coming days, including each weekly one.
  const chargedInNext = (summary, days, ids) => sum(
    summary.charges.filter((charge) => charge.day <= addDays(summary.today, days) && !ids.has(charge.rule)), (charge) => charge.cents);

  // Each subscription once, by when it renews next: "overdue", "week" (the next 7 days) or a month like "2027-01".
  function renewals({ active, today }, ids) {
    const week = addDays(today, 7), groups = new Map();
    for (const rule of active) {
      const period = rule.next_on < today ? "overdue" : rule.next_on <= week ? "week" : rule.next_on.slice(0, 7);
      if (!groups.has(period)) groups.set(period, []);
      groups.get(period).push(rule);
    }
    return [...groups].map(([period, group]) => ({ period, rules: group, total: sum(group.filter((rule) => !ids.has(rule.id)), spentCents) }));
  }

  // A squarified treemap: areas match the weights (positive, largest first for the best shapes), and tiles stay close to square.
  function treemap(weights, width, height) {
    const total = sum(weights, (weight) => weight);
    if (!(total > 0 && width > 0 && height > 0)) return weights.map(() => ({ x: 0, y: 0, width: 0, height: 0 }));
    const areas = weights.map((weight) => weight * width * height / total);
    const free = { x: 0, y: 0, width, height };
    const out = [];
    for (let start = 0; start < areas.length;) {
      const side = Math.min(free.width, free.height);
      if (side <= 0) { out.push({ x: free.x, y: free.y, width: 0, height: 0 }); start += 1; continue; }
      const worst = (row) => {
        const area = sum(row, (value) => value);
        return Math.max(side * side * Math.max(...row) / (area * area), area * area / (side * side * Math.min(...row)));
      };
      let end = start + 1;
      while (end < areas.length && worst(areas.slice(start, end + 1)) <= worst(areas.slice(start, end))) end += 1;
      const row = areas.slice(start, end), thickness = sum(row, (value) => value) / side, vertical = free.width >= free.height;
      let offset = 0;
      for (const area of row) {
        const length = area / thickness;
        out.push(vertical ? { x: free.x, y: free.y + offset, width: thickness, height: length }
          : { x: free.x + offset, y: free.y, width: length, height: thickness });
        offset += length;
      }
      if (vertical) { free.x += thickness; free.width = Math.max(0, free.width - thickness); }
      else { free.y += thickness; free.height = Math.max(0, free.height - thickness); }
      start = end;
    }
    return out;
  }

  // The map that best keeps the real proportions without getting tall, with every tile passing `fits(index, width, height)`.
  // Small weights are raised, then large ones lowered, so a cheaper tile is never bigger than a pricier one.
  function readableMap(weights, width, first, fits) {
    if (!weights.length) return { frames: [], height: first };
    const average = sum(weights, (weight) => weight) / weights.length, largest = Math.max(...weights);
    let best = null, last = null;
    for (let height = first; height <= 4000 && !(best && height >= best.score); height += 30) {
      search: for (let step = 0; step <= 20; step += 1) {
        const floor = average * Math.min(1, step / 10), cap = largest - (largest - average) * Math.max(0, step - 10) / 10;
        const adjusted = weights.map((weight) => Math.min(cap, Math.max(weight, floor)));
        // Text is wider than it's tall, so tiles may need to be too.
        for (const stretch of [1, 1.5, 2, 2.6]) {
          const frames = treemap(adjusted, width, height * stretch).map((frame) => ({ ...frame, y: frame.y / stretch, height: frame.height / stretch }));
          last = { frames, height };
          if (!frames.every((frame, i) => fits(i, frame.width, frame.height))) continue;
          const score = height * (1 + step * 0.04 + Math.max(0, step - 10) * 0.03);
          if (!best || score < best.score) best = { frames, height, score };
          break search;
        }
      }
    }
    return best ?? last;
  }

  // Undefined leaves membership untouched, allowing older servers/clients to keep working.
  function membershipArgs(choice, supported) {
    if (choice == null) return {};
    if (!supported) throw new Error("This sync server needs the Subscriptions update before it can save membership changes.");
    return { p_subscription: choice };
  }

  return { isSubscription, completeUpcoming, summarize, annualCost, costPer, annualWithout, monthlyWithout, runningTotal, chargesIn, occasionalCharges, colors, chargedInNext, renewals, treemap, readableMap, membershipArgs };
})();
