import { router } from "expo-router";
import { useMemo, useRef, useState, type ComponentRef } from "react";
import { Pressable, StyleSheet, Text, TextInput, View } from "react-native";
import { addDays, nearDay, type Day } from "../core/day";
import { checkPurchase, guessCategory, incomeName, lowestFrom, nextIncome, type PurchaseVerdict } from "../core/engine";
import { amountInput, parseMoney, type Cents, type Money } from "../core/money";
import { store, useMoney, usePocket } from "../data/store";
import { Card, SectionTitle, tap, useToast } from "./components";
import { useEveryday } from "./derived";
import { DayPicker, ErrorText } from "./form";
import { Icon } from "./Icon";
import { DISPLAY, useColors } from "./theme";

const LOOKS = {
  yes: { icon: "checkmark.circle.fill", color: "accent" },
  maybe: { icon: "exclamationmark.circle.fill", color: "warn" },
  no: { icon: "xmark.circle.fill", color: "neg" },
} as const;

/** The answer in words, and the one reason that decides it. The same words as Pocket for Mac. */
function words(v: PurchaseVerdict, money: Money, today: Day, until: string): { answer: keyof typeof LOOKS; text: string; reason?: string } {
  switch (v.kind) {
    case "yes": return {
      answer: "yes", text: "Yes, you can afford it",
      reason: !v.note ? undefined
        : v.note.kind === "untilIncome" ? `You'd still have ${money.string(v.note.left)} until ${until}.`
        : v.note.kind === "shortBefore" ? `But you're set to go below zero around ${nearDay(v.note.day, today)}, before you'd buy it.`
        : `But you're set to go below zero around ${nearDay(v.note.day, today)}, with or without it.`,
    };
    case "tight": return { answer: "maybe", text: "Yes, but it would be tight", reason: `You'd be down to about ${money.whole(v.lowest)} around ${nearDay(v.day, today)}.` };
    case "spendLess": return {
      answer: "maybe", text: "Only if you spend less than usual",
      reason: `You'd have ${money.string(v.left)} until ${until}. You usually spend about ${money.whole(v.usual)}.`,
    };
    case "spendLessBy": return {
      answer: "maybe", text: "Only if you spend less than usual",
      reason: `At your usual pace, you'd go below zero around ${nearDay(v.day, today)}${v.insteadOf ? ` instead of ${nearDay(v.insteadOf, today)}` : ""}.`,
    };
    case "needsIncome": return {
      answer: "maybe", text: "Only if the money you're waiting for arrives",
      reason: v.cents > 0 ? `Without that ${money.string(v.cents)}, you couldn't cover your bills.` : "Otherwise you couldn't cover your bills.",
    };
    case "missesBill": return { answer: "no", text: "No, you couldn't cover your bills", reason: `You wouldn't have enough for ${v.bill} on ${nearDay(v.day, today)}.` };
    case "notEnough": return {
      answer: "no", text: "No, it's more than you have",
      reason: v.day === today ? `You have ${money.string(v.have)}.` : `You'd have ${money.string(v.have)} on ${nearDay(v.day, today)}.`,
    };
    case "alreadyShort": return { answer: "no", text: "No, your bills aren't covered yet", reason: `Even without it, you'd be short on ${nearDay(v.day, today)}.` };
  }
}

/** "Can I afford it?": a price and a day in, a yes or no out. Nothing is saved until it's added. */
export function AffordCard() {
  const c = useColors();
  const money = useMoney();
  const toast = useToast();
  const { today, balance, upcoming, entries, rules, presets, range, includeEveryday } = usePocket();
  const everyday = useEveryday();
  const [price, setPrice] = useState("");
  const [picked, setPicked] = useState<Day | null>(null);
  const [name, setName] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);

  // The app can stay open past midnight, and a purchase can't be in the past.
  const day = picked && picked > today ? picked : today;
  const cents = parseMoney(price);
  const check = useMemo(
    () => (cents == null ? null : checkPurchase({ cents, day }, { today, balance, upcoming, entries, rules }, range, everyday, includeEveryday)),
    [cents, day, today, balance, upcoming, entries, rules, range, everyday, includeEveryday],
  );
  // Everyday spending makes a later balance a guess, and cents would hide that.
  const guess = !!check && check.after.everyday > 0;
  const amount = (v: Cents) => (guess ? money.whole(v) : money.string(v));
  const next = nextIncome(upcoming, today);
  const answer = check ? words(check.verdict, money, today, next ? incomeName(next) : "then") : null;
  const look = answer ? LOOKS[answer.answer] : LOOKS.yes;
  const priceField = useRef<ComponentRef<typeof TextInput>>(null);
  const nameField = useRef<ComponentRef<typeof TextInput>>(null);
  const [focused, setFocused] = useState<"price" | "name" | null>(null);
  const well = (field: "price" | "name") => [styles.well, { backgroundColor: c.bg, borderColor: focused === field ? c.accent : c.line }];

  const reset = () => { setPrice(""); setPicked(null); setName(""); setError(""); };

  const save = async () => {
    if (cents == null || busy) return;
    const label = name.trim();
    // The empty field is the message.
    if (!label) { nameField.current?.focus(); return; }
    setError("");
    setBusy(true);
    try {
      const category = guessCategory(label, false, entries, presets);
      const id = day === today
        ? await store.addEntry({ cents: -cents, label, day, category })
        : await store.addRule({ cents: -cents, label, day, category, cadence: "monthly", times: 1, auto: true });
      reset();
      if (id === null) toast({ text: "You're offline. Saved here, and it'll sync when you're back." });
      else toast({
        text: `${day === today ? "Added" : "Scheduled"} ${money.string(-cents, true)} · ${label}`,
        action: { label: "Edit", run: () => router.push({ pathname: "/entry", params: day === today ? { id } : { rule: id } }) },
      });
    } catch (e) {
      setError(e instanceof Error && !/HTTP|fetch|reach/i.test(e.message) ? e.message : "Couldn't save. Check your connection and try again.");
    } finally {
      setBusy(false);
    }
  };

  /** What a balance is now, and what it would be. */
  const change = (title: string, before: Cents, after: Cents) => (
    <View style={styles.row} accessible accessibilityLabel={`${title}: ${amount(before)} now, ${amount(after)} if you buy it`}>
      <Text style={[styles.body, { color: c.muted, flex: 1 }]} numberOfLines={1}>{title}</Text>
      <Text style={[styles.cell, { color: c.muted }]}>{amount(before)}</Text>
      <Icon name="arrow.right" size={11} color={c.faint} weight="bold" />
      <Text style={[styles.cell, { color: after < 0 ? c.neg : c.ink, fontWeight: "700" }]}>{amount(after)}</Text>
    </View>
  );
  const action = day === today ? "Log as Spent" : "Add to Plan";
  const ready = !!name.trim();

  return (
    <>
      <SectionTitle title="Can I afford it?" meta={price ? "Clear" : undefined} onMeta={price ? reset : undefined} />
      <Card style={{ padding: 16, gap: 16 }}>
        <Pressable accessible={false} onPress={() => priceField.current?.focus()} style={well("price")}>
          <Text style={[styles.price, { color: price ? c.muted : c.faint }]}>{money.symbol}</Text>
          <TextInput
            ref={priceField}
            value={price}
            onChangeText={(t) => { setPrice(amountInput(t)); setError(""); }}
            onFocus={() => setFocused("price")}
            onBlur={() => setFocused(null)}
            placeholder="0"
            placeholderTextColor={c.faint}
            keyboardType="decimal-pad"
            accessibilityLabel="Price"
            style={[styles.price, styles.input, { color: c.ink }]}
          />
          <DayPicker value={day} onChange={setPicked} label="Buy it on" minimum={today} maximum={addDays(today, 365)} />
        </Pressable>
        {check && answer ? (
          <>
            <View style={{ flexDirection: "row", gap: 9 }} accessible accessibilityLiveRegion="polite" accessibilityLabel={`${answer.text}. ${answer.reason ?? ""}`}>
              <View style={{ paddingTop: 1 }}><Icon name={look.icon} size={22} color={c[look.color]} weight="semibold" /></View>
              <View style={{ flex: 1, gap: 2 }}>
                <Text style={[styles.verdict, { color: c.ink }]}>{answer.text}</Text>
                {answer.reason ? <Text style={[styles.body, { color: c.muted }]}>{answer.reason}</Text> : null}
              </View>
            </View>
            <View style={{ gap: 7 }}>
              {/* What comes before the purchase isn't changed by it. */}
              {change(day === today ? "Lowest balance" : `Lowest after ${nearDay(day, today)}`, lowestFrom(check.before, day).balance, lowestFrom(check.after, day).balance)}
              {change(`Left on ${nearDay(check.after.end, today)}`, check.before.endBalance, check.after.endBalance)}
            </View>
            <View>
              <Pressable accessible={false} onPress={() => nameField.current?.focus()} style={well("name")}>
                <TextInput
                  ref={nameField}
                  value={name}
                  onChangeText={(t) => { setName(t); setError(""); }}
                  onFocus={() => setFocused("name")}
                  onBlur={() => setFocused(null)}
                  placeholder="What is it?"
                  placeholderTextColor={c.muted}
                  accessibilityLabel="What is it?"
                  returnKeyType="done"
                  onSubmitEditing={() => { if (ready) void save(); }}
                  maxLength={120}
                  style={[styles.input, { color: c.ink, fontSize: 16 }]}
                />
                <Pressable
                  onPress={() => { tap(); void save(); }}
                  disabled={busy}
                  accessibilityRole="button"
                  accessibilityState={{ busy, disabled: busy }}
                  style={({ pressed }) => [styles.action, { backgroundColor: ready ? c.accent : c.chip, opacity: busy ? 0.5 : pressed ? 0.8 : 1 }]}
                >
                  <Text style={{ color: ready ? c.accentInk : c.ink, fontSize: 15, fontWeight: "600" }}>{busy ? "Saving…" : action}</Text>
                </Pressable>
              </Pressable>
              <ErrorText>{error}</ErrorText>
            </View>
          </>
        ) : (
          <Text style={[styles.body, { color: c.muted }]}>
            {price ? "Enter a price like 45 or 1,200.50." : "Enter a price to see what you'd have left. Nothing is saved until you add it."}
          </Text>
        )}
      </Card>
    </>
  );
}

const styles = StyleSheet.create({
  /** A soft field that can hold a control beside what's typed. */
  well: { flexDirection: "row", alignItems: "center", gap: 4, minHeight: 52, borderRadius: 14, borderWidth: 1, paddingLeft: 14, paddingRight: 6 },
  price: { fontSize: 26, fontWeight: "700", fontFamily: DISPLAY, fontVariant: ["tabular-nums"] },
  input: { flex: 1, minHeight: 50, paddingVertical: 0 },
  action: { borderRadius: 9, minHeight: 40, paddingHorizontal: 14, alignItems: "center", justifyContent: "center" },
  verdict: { fontSize: 18, lineHeight: 24, fontWeight: "700", fontFamily: DISPLAY },
  body: { fontSize: 15, lineHeight: 20 },
  row: { flexDirection: "row", alignItems: "center", gap: 7 },
  cell: { fontSize: 15, lineHeight: 20, textAlign: "right", fontVariant: ["tabular-nums"] },
});
