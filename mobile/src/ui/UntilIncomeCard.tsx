import { useMemo } from "react";
import { StyleSheet, Text, View } from "react-native";
import { daysBetween, nearDay } from "../core/day";
import { incomeName, nextIncome, untilIncome } from "../core/engine";
import type { Cents } from "../core/money";
import { useMoney, usePocket } from "../data/store";
import { Big, Card, SectionTitle } from "./components";
import { useEveryday } from "./derived";
import { Icon } from "./Icon";
import { useColors } from "./theme";

/** "Left until your next paycheck": today's balance without the bills due first. Whether it lasts comes after. */
export function UntilIncomeCard() {
  const c = useColors();
  const money = useMoney();
  const { today, balance, upcoming, entries, rules } = usePocket();
  const perDay = useEveryday()?.perDay ?? 0;
  const next = useMemo(() => nextIncome(upcoming, today), [upcoming, today]);
  const until = useMemo(
    () => (next ? untilIncome({ today, balance, upcoming, entries, rules }, next.day, perDay) : null),
    [next, today, balance, upcoming, entries, rules, perDay],
  );
  if (!next || !until) return null;

  const { left, usual } = until;
  const short = left < 0, lasts = usual <= left;
  const days = daysBetween(today, next.day);
  const unconfirmed = new Set(rules.filter((r) => !r.auto && r.cents > 0).map((r) => r.id));
  // Income that has to be confirmed might not come on the day. Non-breaking, so a line never ends in the middle of the date.
  const when = `${next.label} ${unconfirmed.has(next.ruleID) ? "is due" : "arrives"} ${days === 1 ? "tomorrow" : `${nearDay(next.day, today).replace(/ /g, "\u00a0")}, in\u00a0${days}\u00a0days`}.`;
  const meaning = short ? "Your bills come to more than you have." : until.bills > 0 ? "What you have after your bills." : "You have no bills before then.";
  // The forecast above counts this income, so the two can disagree.
  const waiting = upcoming.filter((o) => o.day < next.day && unconfirmed.has(o.ruleID));
  const total = money.string(waiting.reduce((sum, o) => sum + o.cents, 0));

  const line = (title: string, cents: Cents, color: string, signed = false) => (
    <View style={styles.line} accessible accessibilityLabel={`${title}: ${money.string(cents, signed)}`}>
      <Text style={[styles.body, { color: c.muted, flex: 1 }]}>{title}</Text>
      <Text style={[styles.amount, { color }]}>{money.string(cents, signed)}</Text>
    </View>
  );

  return (
    <>
      <SectionTitle title={`${short ? "Short before" : "Left until"} ${incomeName(next)}`} />
      <Card style={{ padding: 16 }}>
        <Big style={{ fontSize: 34, letterSpacing: -0.8, color: short ? c.neg : lasts ? c.accent : c.warn }} numberOfLines={1} adjustsFontSizeToFit>
          {money.string(Math.abs(left))}
        </Big>
        <Text style={[styles.body, { color: c.muted, marginTop: 2 }]}>{meaning} {when}</Text>
        {/* Adds up to the amount above it. */}
        <View style={{ marginTop: 12, gap: 6 }}>
          {line("Today's balance", until.start, until.start < 0 ? c.neg : c.ink)}
          {until.income > 0 ? line(`Income through ${nearDay(until.lowDay, today)}`, until.income, c.pos, true) : null}
          {until.bills > 0 ? line(until.allBills ? `Bills before ${nearDay(next.day, today)}` : `Bills through ${nearDay(until.lowDay, today)}`, -until.bills, c.neg) : null}
        </View>
        {!short && usual > 0 ? (
          <View style={styles.usual}>
            <View style={{ paddingTop: 1 }}>
              <Icon name={lasts ? "checkmark.circle.fill" : "exclamationmark.circle.fill"} size={18} color={lasts ? c.accent : c.warn} />
            </View>
            <Text style={[styles.body, { color: c.ink, flex: 1 }]}>
              You usually spend about {money.whole(usual)} in that time, so it {lasts ? "should last" : "could run out first"}.
            </Text>
          </View>
        ) : null}
        {waiting.length ? (
          <Text style={{ color: c.muted, fontSize: 13, lineHeight: 18, marginTop: 8 }}>
            {waiting.length === 1 ? `${waiting[0].label} (${total})` : `${total} you're waiting for`}{" isn't counted until it arrives."}
          </Text>
        ) : null}
      </Card>
    </>
  );
}

const styles = StyleSheet.create({
  body: { fontSize: 15, lineHeight: 20 },
  line: { flexDirection: "row", alignItems: "baseline", gap: 8 },
  amount: { fontSize: 15, fontWeight: "600", fontVariant: ["tabular-nums"] },
  usual: { flexDirection: "row", gap: 8, marginTop: 14 },
});
