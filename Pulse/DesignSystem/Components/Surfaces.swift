import SwiftUI
import PulseCore

// MARK: - Panels

extension View {
    /// A grouping panel on the canvas: a solid card with a hairline, or — at
    /// low `strength`, which callers use for panels nested inside a panel —
    /// a flat sunken inset, so nesting never stacks two borders.
    @ViewBuilder
    func fieldPanel(
        _ theme: Palette.Theme,
        radius: CGFloat = Layout.Radius.card,
        strength: Double = 0.12
    ) -> some View {
        if strength < 0.1 {
            background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Brand.cardSunken))
        } else {
            surfaceCard(radius: radius)
        }
    }
}

// MARK: - Dotted rule

/// The divider between rows: a line of round dots.
///
/// Quieter than a hairline at the same weight — the eye reads it as a
/// pause, not a wall — and it is the one ornament the interface allows
/// itself. Rows sit on the page between these rather than in boxes.
struct DottedRule: View {
    var color: Color = Brand.hairline

    var body: some View {
        GeometryReader { geometry in
            Path { path in
                path.move(to: CGPoint(x: 0.75, y: 0.75))
                path.addLine(to: CGPoint(x: geometry.size.width, y: 0.75))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.01, 4]))
        }
        .frame(height: 1.5)
        .accessibilityHidden(true)
    }
}

// MARK: - Pills

/// A smaller action, in the same glass as `PulseButtonStyle`.
struct PillButtonStyle: ButtonStyle {
    enum Prominence {
        /// Tinted glass — the single most important action in its area.
        case primary
        /// Clear glass — secondary actions.
        case secondary
        /// No glass: a word with a hairline, for actions inside content
        /// ("Rules & resolution") that must not look like floating chrome.
        case quiet
    }

    var prominence: Prominence = .primary
    var tint: Color = Brand.accent
    var onTint: Color = Brand.onAccent
    var fullWidth: Bool = false

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let label = configuration.label
            .font(Typography.buttonSmall)
            .foregroundStyle(foreground)
            .padding(.horizontal, Layout.Space.l)
            .padding(.vertical, Layout.Space.s)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(minHeight: Layout.Size.minimumTapTarget)
            .contentShape(Capsule())

        Group {
            switch prominence {
            case .primary:
                label.glassEffect(.regular.tint(tint).interactive(isEnabled), in: .capsule)
            case .secondary:
                label.glassEffect(.regular.interactive(isEnabled), in: .capsule)
            case .quiet:
                label
                    .overlay(Capsule().strokeBorder(Brand.hairline, lineWidth: 1))
                    .opacity(configuration.isPressed ? 0.6 : 1)
                    .animation(Motion.press, value: configuration.isPressed)
            }
        }
        .opacity(isEnabled ? 1 : 0.4)
    }

    private var foreground: Color {
        switch prominence {
        case .primary: onTint
        case .secondary, .quiet: tint
        }
    }
}

extension ButtonStyle where Self == PillButtonStyle {
    static var pill: PillButtonStyle { PillButtonStyle() }

    static func pill(
        _ prominence: PillButtonStyle.Prominence = .primary,
        tint: Color = Brand.accent,
        onTint: Color = Brand.onAccent,
        fullWidth: Bool = false
    ) -> PillButtonStyle {
        PillButtonStyle(prominence: prominence, tint: tint, onTint: onTint, fullWidth: fullWidth)
    }
}

/// A round glass icon button; tinted ink when on.
///
/// Interactive glass in a circle, so it presses and catches light exactly
/// like the buttons in the navigation bar beside it, at a fixed 44pt.
struct CircleIconButton: View {
    let systemName: String
    var tint: Color = Brand.ink
    var size: CGFloat = Layout.Size.iconButton
    var isOn: Bool = false
    var accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(isOn ? Brand.onAccent : tint)
                .frame(width: size, height: size)
                .contentTransition(.symbolEffect(.replace))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(isOn ? .regular.tint(Brand.accent).interactive() : .regular.interactive(), in: .circle)
        .animation(Motion.quick, value: isOn)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isOn ? [.isSelected, .isButton] : [.isButton])
    }
}

// MARK: - Text button

/// A word-only button ("Max", "Paste", "Edit"): its own font and colour,
/// a full 44pt target however short the word, and a press you can see.
struct TextButtonStyle: ButtonStyle {
    var font: Font = Typography.buttonSmall
    var ink: Color = Brand.ink

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(font)
            .foregroundStyle(ink)
            .padding(.horizontal, Layout.Space.xs)
            .frame(minWidth: Layout.Size.minimumTapTarget, minHeight: Layout.Size.minimumTapTarget)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.5 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == TextButtonStyle {
    static var text: TextButtonStyle { TextButtonStyle() }
    static func text(_ ink: Color, font: Font = Typography.buttonSmall) -> TextButtonStyle {
        TextButtonStyle(font: font, ink: ink)
    }
}

// MARK: - Chips

/// A selectable filter chip. Selected chips invert to ink — the clearest
/// state signal without adding a checkmark — and unselected ones are just
/// their word, with no outline, so a row of them reads as one quiet line.
struct FilterChip: View {
    let title: String
    var systemImage: String?
    let isSelected: Bool
    /// The selected fill.
    var tint: Color = Brand.ink
    var onTint: Color = Brand.canvas
    let action: () -> Void

    var body: some View {
        Button(action: action) { label }
            .buttonStyle(PressableStyle())
            .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private var label: some View {
        HStack(spacing: Layout.Space.xs) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .medium))
            }
            // One font in both states: switching weight on selection
            // changed the chip's width and reflowed the whole row.
            Text(title)
                .font(Typography.subheadlineMedium)
        }
        .foregroundStyle(isSelected ? onTint : Brand.inkSecondary)
        .padding(.horizontal, Layout.Space.m)
        .padding(.vertical, Layout.Space.s)
        .frame(minHeight: 36)
        // The fill is part of the label so it presses with the text.
        .background(Capsule().fill(isSelected ? tint : Color.clear))
        // A 36pt chip with a 44pt target.
        .padding(.vertical, Layout.Space.xs)
        .contentShape(Capsule())
        .animation(Motion.quick, value: isSelected)
    }
}

// MARK: - Category tabs

/// A row of categories, each an icon over its name, with a line under the
/// one that is selected.
///
/// The pattern travel apps use for browsing by kind of place: icons make a
/// long row scannable without reading it, and the underline slides from
/// one choice to the next rather than blinking, so the eye follows the
/// change. Unselected items are quieter, not hidden.
struct CategoryTabs<Item: Identifiable & Hashable>: View {
    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String
    let icon: (Item) -> String
    var onChange: ((Item) -> Void)?

    @Namespace private var underline
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: Layout.Space.xl) {
                    ForEach(items) { item in
                        tab(item)
                            .id(item.id)
                    }
                }
                .padding(.horizontal, Layout.gutter)
            }
            .onChange(of: selection) { _, item in
                withAnimation(Motion.standard) { proxy.scrollTo(item.id, anchor: .center) }
            }
        }
        .overlay(alignment: .bottom) {
            DottedRule()
        }
    }

    private func tab(_ item: Item) -> some View {
        let isSelected = item == selection
        return Button {
            guard !isSelected else { return }
            withAnimation(Motion.standard) { selection = item }
            onChange?(item)
        } label: {
            VStack(spacing: Layout.Space.s) {
                // At accessibility text sizes the labels carry the row
                // alone: the icons would only crowd the words.
                if !typeSize.isAccessibilitySize {
                    Image(systemName: icon(item))
                        .font(.system(size: 20, weight: .medium))
                        .symbolEffect(.bounce, value: isSelected)
                        .frame(height: 24)
                }
                Text(title(item))
                    .font(Typography.captionMedium)
                    .lineLimit(1)
                    .fixedSize()
                ZStack {
                    Capsule().fill(Color.clear).frame(height: 2)
                    if isSelected {
                        Capsule()
                            .fill(Brand.ink)
                            .frame(height: 2)
                            .matchedGeometryEffect(id: "underline", in: underline)
                    }
                }
            }
            .foregroundStyle(isSelected ? Brand.ink : Brand.inkTertiary)
            .frame(minWidth: Layout.Size.minimumTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(title(item))
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : [.isButton])
    }
}
