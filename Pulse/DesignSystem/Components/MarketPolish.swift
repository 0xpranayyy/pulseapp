import SwiftUI
import PulseCore

/// "Live" as a quiet signal beside the market's facts: a breathing dot and
/// one word, instead of a pill competing with the question.
struct LivePricesDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        HStack(spacing: Layout.Space.xs) {
            ZStack {
                Circle()
                    .fill(Brand.yesInk.opacity(0.35))
                    .frame(width: 14, height: 14)
                    .scaleEffect(pulse ? 1 : 0.4)
                    .opacity(pulse ? 0 : 1)
                Circle()
                    .fill(Brand.yesInk)
                    .frame(width: 7, height: 7)
            }
            .frame(width: 14, height: 14)
            Text("Live")
                .font(Typography.captionMedium)
                .foregroundStyle(Brand.inkSecondary)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { pulse = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Live prices")
    }
}

/// The chart's time ranges as one glass track with a lilac thumb that
/// slides to the range picked.
struct RangePicker: View {
    let selection: PriceHistoryInterval
    let pick: (PriceHistoryInterval) -> Void

    @Namespace private var thumb
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(PriceHistoryInterval.allCases, id: \.self) { interval in
                let selected = interval == selection
                Button {
                    guard !selected else { return }
                    withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.82)) {
                        pick(interval)
                    }
                } label: {
                    Text(interval.displayName)
                        .font(selected ? Typography.captionMedium : Typography.caption)
                        .foregroundStyle(selected ? Brand.onLilacLine : Brand.inkSecondary)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(Brand.lilacLine)
                                    .matchedGeometryEffect(id: "thumb", in: thumb)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
        }
        .padding(4)
        .background(Capsule().fill(Brand.card))
        .overlay(Capsule().strokeBorder(Brand.hairline.opacity(0.5), lineWidth: 0.5))
    }
}
