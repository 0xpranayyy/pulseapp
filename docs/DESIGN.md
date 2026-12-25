# Design

Pulse's look is called **Quiet**: nothing on the page that doesn't mean something.

## The mark is a market

A solid circle cut at its odds: 62 on one side, 38 on the other. It is the app icon, the launch screen, the Home tab and the opening, and because it is a price, it can move. The same split shows real odds across the app, and Pip, the mascot, is built from it.

## Colour carries meaning

| Colour | Means |
|---|---|
| Ink and paper | Everything by default, in three strengths |
| Lilac `A797FF` | Pulse itself, the leading side, the live one |
| Violet `5B3FD6` | Pulse on a light page |
| Green and red | Yes and No, up and down. Nothing else |

A market's own picture tints the top of its page. Team cards use the teams' colours. Every colour in `Brand` has a light and a dark form, checked for 4.5:1 text contrast.

## Type

One family, **Allo** by Josh Puckett (OFL-1.1, bundled with its licence). Medium by default and SemiBold at the heaviest, so size and ink do the work. Sentence case everywhere. Numbers that tick use tabular figures, so nothing jitters. Every size follows Dynamic Type.

## Layout

- Rows sit on the page, divided by dotted rules. Cards are for things you act on.
- A card holds one number and a short label. Explanations are a tap away.
- Every gap is on one scale: 2, 4, 8, 12, 16, 24, 32, 64.
- Liquid Glass only on what floats: the tab bar, navigation, buy buttons and sheets.
- SF Symbols, one weight.

## Motion and haptics

- Nothing moves unless it means something: a price changed, a trade landed, you went somewhere.
- Loading keeps the final layout, so content never jumps.
- Reduce Motion replaces movement with a plain fade.
- Each haptic has one meaning (`Pulse/App/Haptics.swift`). Nothing is felt on scroll or a ticking price.

## Try to break it

Debug builds take `-PulseData stress`: 200-character titles, right-to-left text, 1% and 99% odds, broken pictures. A screen isn't finished until it survives that at the largest text size.

## Boards

`docs/design/` holds the boards behind these decisions, including the directions that were turned down. They are drawings, not the app. The scripts that made them are in `Supporting/render/`.
