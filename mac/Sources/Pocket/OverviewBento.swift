import PocketCore
import SwiftUI

/// Two-card Apple Card–style visual glance: where your balance is headed and where this month's money went.
struct OverviewBentoGrid: View {
    @EnvironmentObject var store: Store
    let wide: Bool
    var onOpenPlan: () -> Void
    var onOpenCategories: () -> Void

    var body: some View {
        let layout = wide
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 14))
            : AnyLayout(VStackLayout(spacing: 12))
        layout {
            BalanceTrajectoryCard(action: onOpenPlan)
            MonthlySpendingCard(action: onOpenCategories)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Interactive container for an Overview bento card with crisp elevation and immediate pointer-down feedback.
private struct BentoCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration) }
    private struct Label: View {
        let configuration: Configuration
        @State private var hover = false
        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let hoverStroke: Color? = hover
                ? (colorScheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.12))
                : nil
            configuration.label
                .padding(.horizontal, 16)
                .padding(.vertical, 15)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .modifier(SurfaceElevationModifier(radius: 16, borderColor: hoverStroke))
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.988 : 1)
                .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 1), value: configuration.isPressed)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hover)
                .onHover { hover = $0 }
        }
    }
}

/// Left bento card: real projected balance curve with zero crossing and next upcoming payment.
struct BalanceTrajectoryCard: View {
    @EnvironmentObject var store: Store
    var action: () -> Void

    var body: some View {
        let projection = store.projection()
        let runway = store.runway
        let nextStep = projection.steps.first { !$0.occurrence.overdue }

        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Where it's headed")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.muted)
                    Spacer(minLength: 6)
                    HStack(spacing: 2) {
                        Text("Plan")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .opacity(0.65)
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.muted)
                }

                headline(projection: projection, runway: runway)
                    .padding(.top, 4)

                BalanceSparkline(projection: projection)
                    .frame(height: 62)
                    .padding(.top, 10)

                Spacer(minLength: 10)

                footer(projection: projection, nextStep: nextStep)
            }
        }
        .buttonStyle(BentoCardButtonStyle())
        .help("Open Plan to inspect the full forecast")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens Plan to view your full forecast")
    }

    @ViewBuilder
    private func headline(projection: Projection, runway: Projection.Runway?) -> some View {
        if let runway {
            let words = runway.text(store.range)
            Text("\(words.lead) \(words.strong)")
                .font(.system(size: 20, weight: .bold))
                .tracking(-0.35)
                .foregroundStyle(runway.warn ? Palette.negative : Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        } else {
            store.money.quietCents(
                store.balance,
                size: 22,
                weight: .bold,
                color: store.balance < 0 ? Palette.negative : Palette.ink,
                quiet: store.balance < 0 ? Palette.negative.opacity(0.75) : Palette.muted
            )
            .monospacedDigit()
            .lineLimit(1)
        }
    }

    @ViewBuilder
    private func footer(projection: Projection, nextStep: Projection.Step?) -> some View {
        if let occ = nextStep?.occurrence {
            let kind = occ.cents < 0 ? "Next bill" : "Next income"
            HStack(spacing: 6) {
                Text("\(kind): \(occ.label) (\(occ.day.short))")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text(store.money.string(occ.cents, signed: true))
                    .font(.system(size: 11.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(occ.cents > 0 ? Palette.accent : Palette.ink)
                    .fixedSize()
            }
        } else if let everyday = store.everyday, store.includeEveryday {
            HStack(spacing: 6) {
                Text("Everyday pace")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.muted)
                Spacer(minLength: 6)
                Text("≈ \(store.money.whole(everyday.weekly))/wk")
                    .font(.system(size: 11.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Palette.ink)
            }
        } else {
            Text("Add a bill or paycheck in Plan to project ahead.")
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
        }
    }
}

/// Minimal, high-craft balance trajectory curve drawn directly from `Projection.points`.
private struct BalanceSparkline: View {
    let projection: Projection

    private var samples: [(t: Double, value: Double)] {
        let total = max(Double(projection.days), 1)
        var out: [(Double, Double)] = [(0, Double(projection.start) / 100)]
        let todayAfter = projection.points.last { $0.day == projection.today }?.balance ?? projection.start
        if todayAfter != projection.start {
            out.append((0.002, Double(todayAfter) / 100))
        }
        for point in projection.points where point.day > projection.today {
            let t = Double(projection.today.days(until: point.day)) / total
            let tBefore = max(0, t - 0.004)
            out.append((tBefore, Double(point.before) / 100))
            out.append((t, Double(point.balance) / 100))
        }
        out.append((1, Double(projection.endBalance) / 100))
        return out
    }

    var body: some View {
        let pts = samples
        let rawValues = pts.map(\.value)
        let minVal = min(0, rawValues.min() ?? 0)
        let maxVal = max(0, rawValues.max() ?? 0)
        let span = max(maxVal - minVal, 10)
        let top = maxVal + span * 0.14
        let bottom = minVal < 0 ? minVal - span * 0.16 : -span * 0.12

        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            guard w > 4, h > 4 else { return }

            func yFor(_ val: Double) -> CGFloat {
                let norm = (val - bottom) / max(top - bottom, 1)
                return h * (1 - CGFloat(norm))
            }

            let zeroY = min(max(yFor(0), 6), h - 6)

            // Subtle dashed $0 baseline.
            var zeroLine = Path()
            zeroLine.move(to: CGPoint(x: 0, y: zeroY))
            zeroLine.addLine(to: CGPoint(x: w, y: zeroY))
            ctx.stroke(
                zeroLine,
                with: .color(Palette.muted.opacity(0.28)),
                style: StrokeStyle(lineWidth: 1, dash: [3, 3])
            )

            // "$0" micro-label perched cleanly above the right end of the zero line.
            let label = ctx.resolve(Text("$0").font(.system(size: 9, weight: .medium)).foregroundStyle(Palette.muted.opacity(0.75)))
            ctx.draw(label, at: CGPoint(x: w - 2, y: max(8, zeroY - 7)), anchor: .trailing)

            let screenPts = pts.map { CGPoint(x: CGFloat($0.t) * w, y: yFor($0.value)) }
            guard screenPts.count >= 2 else { return }

            var linePath = Path()
            linePath.move(to: screenPts[0])
            for p in screenPts.dropFirst() { linePath.addLine(to: p) }

            var fillPath = linePath
            fillPath.addLine(to: CGPoint(x: screenPts.last!.x, y: zeroY))
            fillPath.addLine(to: CGPoint(x: screenPts.first!.x, y: zeroY))
            fillPath.closeSubpath()

            let zeroStop = min(max(Double(zeroY / h), 0.01), 0.99)
            let areaGradient = Gradient(stops: [
                .init(color: Palette.accent.opacity(0.18), location: 0),
                .init(color: Palette.accent.opacity(0.02), location: zeroStop),
                .init(color: Palette.negative.opacity(0.18), location: zeroStop),
                .init(color: Palette.negative.opacity(0.03), location: 1),
            ])
            ctx.fill(fillPath, with: .linearGradient(areaGradient, startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))

            let strokeGradient = Gradient(stops: [
                .init(color: Palette.accent, location: 0),
                .init(color: Palette.accent, location: zeroStop),
                .init(color: Palette.negative, location: zeroStop),
                .init(color: Palette.negative, location: 1),
            ])
            ctx.stroke(
                linePath,
                with: .linearGradient(strokeGradient, startPoint: .zero, endPoint: CGPoint(x: 0, y: h)),
                style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
            )

            // Highlight the first point where balance crosses below zero, or the ending point if staying positive.
            if let crossing = firstZeroCrossing(in: screenPts, zeroY: zeroY) {
                let dotRect = CGRect(x: crossing.x - 3.5, y: crossing.y - 3.5, width: 7, height: 7)
                ctx.fill(Path(ellipseIn: dotRect), with: .color(Palette.negative))
            } else if let end = screenPts.last {
                let dotColor = projection.endBalance < 0 ? Palette.negative : Palette.accent
                let dotRect = CGRect(x: end.x - 3, y: end.y - 3, width: 6, height: 6)
                ctx.fill(Path(ellipseIn: dotRect), with: .color(dotColor))
            }
        }
        .accessibilityHidden(true)
    }

    private func firstZeroCrossing(in points: [CGPoint], zeroY: CGFloat) -> CGPoint? {
        for i in 1..<points.count {
            let a = points[i - 1], b = points[i]
            if a.y <= zeroY && b.y > zeroY {
                let dy = b.y - a.y
                let frac = dy > 0.001 ? (zeroY - a.y) / dy : 0
                return CGPoint(x: a.x + (b.x - a.x) * frac, y: zeroY)
            }
        }
        return nil
    }
}

/// Right bento card: this month's spending with an Apple Storage–style proportional category bar.
struct MonthlySpendingCard: View {
    @EnvironmentObject var store: Store
    var action: () -> Void

    var body: some View {
        let monthRange = store.today.yearMonth.first...store.today
        let summary = store.ledger.summary(in: monthRange)
        let monthName = store.today.localDate.formatted(.dateTime.month(.wide))
        let topCategories = Array(summary.byCategory.prefix(4))

        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Spent in \(monthName)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.muted)
                    Spacer(minLength: 6)
                    HStack(spacing: 2) {
                        Text("Categories")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .opacity(0.65)
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.muted)
                }

                store.money.quietCents(
                    summary.spent,
                    size: 22,
                    weight: .bold,
                    color: Palette.ink,
                    quiet: Palette.muted
                )
                .monospacedDigit()
                .lineLimit(1)
                .padding(.top, 4)

                CategorySegmentedBar(rows: summary.byCategory, total: summary.spent)
                    .frame(height: 10)
                    .padding(.top, 14)

                Spacer(minLength: 12)

                if topCategories.isEmpty {
                    Text("No spending recorded yet this month.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                } else {
                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)],
                        alignment: .leading,
                        spacing: 6
                    ) {
                        ForEach(topCategories, id: \.category) { row in
                            let catID = row.category == Categories.uncategorized ? nil : row.category
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(Categories.tint(catID, cents: -1))
                                    .frame(width: 7, height: 7)
                                Text(Categories.name(catID))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Palette.muted)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text(store.money.whole(row.cents))
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(Palette.ink)
                                    .monospacedDigit()
                                    .fixedSize()
                            }
                        }
                    }
                }
            }
        }
        .buttonStyle(BentoCardButtonStyle())
        .help("Open Categories to see the full breakdown")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens Categories to explore monthly spending")
    }
}

/// Proportional rounded pill bar showing each spending category's share of the month.
private struct CategorySegmentedBar: View {
    let rows: [CategoryTotal]
    let total: Cents

    var body: some View {
        GeometryReader { geo in
            if total <= 0 || rows.isEmpty {
                Capsule()
                    .fill(Color.primary.opacity(0.06))
            } else {
                let shown = Array(rows.prefix(5))
                let gap: CGFloat = 2.5
                let usable = max(0, geo.size.width - gap * CGFloat(max(0, shown.count - 1)))
                let shownTotal = max(shown.reduce(0) { $0 + $1.cents }, 1)
                HStack(spacing: gap) {
                    ForEach(shown, id: \.category) { row in
                        let catID = row.category == Categories.uncategorized ? nil : row.category
                        let frac = CGFloat(row.cents) / CGFloat(shownTotal)
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(Categories.tint(catID, cents: -1))
                            .frame(width: max(4, usable * frac))
                    }
                }
                .clipShape(Capsule())
            }
        }
        .accessibilityHidden(true)
    }
}
