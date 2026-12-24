import SwiftUI
import PulseCore

/// Today's call on Home: one real Yes/No question, called for free.
///
/// Pip perches on the card's top edge. Before the call: the question, its
/// live chance and Yes or No. After: what you said, how much of the market
/// agrees, and when it settles. Underneath, your week of calls.
struct DailyCallCard: View {
    let call: DailyCall
    let open: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @State private var cheer = false

    private var store: CallJournalStore { environment.calls }
    private var entry: CallEntry? { store.journal.entry(on: call.day) }
    private var chance: Double { call.market.yesProbability ?? 0.5 }
    private var haptics: Bool { environment.settings.hapticsEnabled }
    private var showsPip: Bool { environment.settings.showsPip }

    private let pipSize: CGFloat = 128

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            header
            Button(action: open) { question }
                .buttonStyle(PressableStyle())
            if let entry {
                called(entry)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 6)), removal: .opacity))
            } else {
                choices
                    .transition(.opacity)
            }
            week
        }
        .padding(Layout.Space.l)
        .background(
            RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous)
                .fill(Brand.card)
        )
        .overlay(alignment: .topTrailing) {
            if showsPip {
                // Pip sits on the edge: his seat is 55% down the render, so
                // that line meets the card's top and his feet hang over it.
                PipView(pose: cheer ? .celebrate : .perch, size: pipSize)
                    .offset(x: Layout.Space.xs, y: -pipSize * 0.5)
                    .allowsHitTesting(false)
            }
        }
        .padding(.top, showsPip ? pipSize * 0.42 : 0)
        .animation(Motion.expressive, value: entry?.side)
        // The card is a glance; past the largest standard size the extra
        // words only squeeze the question.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var header: some View {
        HStack(spacing: Layout.Space.s) {
            Text("Today's call")
                .font(Typography.captionMedium)
                .foregroundStyle(Brand.markLilac)
            Text("Free · no money")
                .font(Typography.caption)
                .foregroundStyle(Brand.inkTertiary)
            Spacer(minLength: showsPip ? pipSize * 0.62 : 0)
        }
    }

    private var question: some View {
        HStack(alignment: .top, spacing: Layout.Space.m) {
            MarketArt(url: call.event.imageURL, category: call.event.category,
                      fallbackText: call.question, size: 44)
            VStack(alignment: .leading, spacing: Layout.Space.xs) {
                Text(call.question)
                    .font(Typography.title3)
                    .foregroundStyle(Brand.ink)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .firstTextBaseline, spacing: Layout.Space.xs) {
                    Text(chance, format: .percent.precision(.fractionLength(0)))
                        .font(Typography.probability)
                        .foregroundStyle(Brand.ink)
                        .contentTransition(.numericText(value: chance))
                    Text("chance of Yes")
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the market")
    }

    private var choices: some View {
        HStack(spacing: Layout.Space.s) {
            choice(.yes, label: "Yes", ink: Brand.yesInk)
            choice(.no, label: "No", ink: Brand.noInk)
        }
    }

    private func choice(_ side: CallSide, label: String, ink: Color) -> some View {
        Button {
            guard store.call(side) else { return }
            Haptics.celebrate(enabled: haptics)
            withAnimation(Motion.expressive) { cheer = true }
            Task {
                try? await Task.sleep(for: .seconds(2.2))
                withAnimation(Motion.standard) { cheer = false }
            }
        } label: {
            Text(label)
                .font(Typography.button)
                .foregroundStyle(ink)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(
                    Capsule(style: .continuous).fill(ink.opacity(0.14))
                )
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Call \(label)")
        .accessibilityHint("Free. No money is used.")
    }

    private func called(_ entry: CallEntry) -> some View {
        let agree = entry.side == .yes ? chance : 1 - chance
        let ink = entry.side == .yes ? Brand.yesInk : Brand.noInk
        return VStack(alignment: .leading, spacing: Layout.Space.m) {
            HStack(spacing: Layout.Space.s) {
                Label("You said \(entry.side == .yes ? "Yes" : "No")", systemImage: "checkmark")
                    .font(Typography.captionMedium)
                    .foregroundStyle(ink)
                    .padding(.horizontal, Layout.Space.m)
                    .frame(height: 28)
                    .background(Capsule().fill(ink.opacity(0.14)))
                Spacer(minLength: 0)
                if let end = entry.endsAt {
                    Text("Settles \(end.formatted(.dateTime.month(.abbreviated).day()))")
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkTertiary)
                }
            }
            // Where you stand in the crowd: the bar is the market's chance
            // for your side, the marker is you.
            VStack(alignment: .leading, spacing: Layout.Space.xs) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Brand.hairline.opacity(0.6))
                        Capsule().fill(ink.opacity(0.85))
                            .frame(width: max(6, proxy.size.width * agree))
                    }
                }
                .frame(height: 6)
                Text("\(Int((agree * 100).rounded()))% of the market agrees with you")
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkSecondary)
                    .contentTransition(.numericText())
            }
            Button(action: open) {
                HStack(spacing: Layout.Space.xs) {
                    Text("See the market")
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                }
                .font(Typography.subheadlineMedium)
                .foregroundStyle(Brand.ink)
            }
            .buttonStyle(PressableStyle())
        }
    }

    /// Your last seven days: a filled dot for each day you called, a ring
    /// for today until you do.
    private var week: some View {
        let today = call.day
        let days = (-6...0).compactMap { CallDay.shifted(today, by: $0) }
        let called = Set(store.journal.entries.map(\.day))
        let streak = store.streak
        return HStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                let date = CallDay.date(day) ?? Date()
                VStack(spacing: Layout.Space.xs) {
                    Text(date.formatted(.dateTime.weekday(.narrow)))
                        .font(Typography.caption)
                        .foregroundStyle(day == today ? Brand.ink : Brand.inkTertiary)
                    ZStack {
                        Circle()
                            .strokeBorder(day == today && !called.contains(day) ? Brand.markLilac : .clear, lineWidth: 1.5)
                        Circle()
                            .fill(called.contains(day) ? Brand.markLilac : Brand.hairline.opacity(0.5))
                            .padding(called.contains(day) ? 0 : 4)
                    }
                    .frame(width: 14, height: 14)
                }
                .frame(maxWidth: .infinity)
            }
            if streak > 0 {
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(streak)")
                        .font(Typography.probability)
                        .foregroundStyle(Brand.ink)
                        .contentTransition(.numericText(value: Double(streak)))
                    Text(streak == 1 ? "day" : "days")
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkTertiary)
                }
                .padding(.leading, Layout.Space.m)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(streak > 0 ? "\(streak)-day streak" : "No streak yet")
    }
}

/// A call that just resolved, on Home until it's dismissed.
struct CallResolvedCard: View {
    let entry: CallEntry
    let dismiss: () -> Void

    @Environment(AppEnvironment.self) private var environment

    private var right: Bool { entry.result == .right }

    var body: some View {
        HStack(alignment: .center, spacing: Layout.Space.m) {
            if environment.settings.showsPip {
                PipView(pose: right ? .trophy : .shrug, size: 76)
                    .frame(width: 64, height: 64)
            }
            VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                Text(right ? "You called it." : entry.result == .void ? "No winner this time." : "Not this time.")
                    .font(Typography.title3)
                    .foregroundStyle(Brand.ink)
                Text(entry.question)
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkSecondary)
                    .lineLimit(2)
                if let accuracy = environment.calls.journal.accuracy {
                    Text("\(environment.calls.journal.rightCount) of \(environment.calls.journal.resolved.count) right · \(Int((accuracy * 100).rounded()))%")
                        .font(Typography.caption)
                        .foregroundStyle(right ? Brand.markLilac : Brand.inkTertiary)
                }
            }
            Spacer(minLength: 0)
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Brand.inkTertiary)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Dismiss")
        }
        .padding(Layout.Space.l)
        .background(
            RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous)
                .fill(right ? Brand.markLilac.opacity(0.14) : Brand.card)
        )
        .onAppear {
            if right { Haptics.celebrate(enabled: environment.settings.hapticsEnabled) }
        }
    }
}
