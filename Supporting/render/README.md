# Design render

> **Current:** `redesign.js` (the screens in `docs/redesign.png` and every
> onboarding step in `docs/onboarding.png`) and
> `make_icon.js` (the app icon). The other scripts reproduce earlier designs
> and are kept for reference only; they may not run against today's tokens
> and fonts.

A browser reproduction of Pulse's screens, used to review the design without
a Mac. **It is not the app** — it is HTML built from the same inputs the app
uses, so colour, type and proportion are faithful while behaviour is not.

It reads:

* colour tokens parsed straight out of `PulseCore/.../Design/Brand.swift`
  and `Models/MarketCategory.swift`,
* the bundled Allo faces (woff2 of the same instances the app ships as TTF),
* sizes and spacing copied from `Typography.swift`,
* live markets from the Gamma API and price history from the Data API.

Because the palette is parsed rather than retyped, the render cannot drift
from the app's colours without the parse failing.

## Running it

```sh
cd Supporting/render && SCALE=2 node redesign.js
node make_icon.js ../../Pulse/Assets.xcassets/AppIcon.appiconset/AppIcon.png
```

## What it cannot show

Liquid Glass. The browser's `backdrop-filter` is blur plus a wash, which is
the same idea, but iOS 26 adds specular edges and refraction that only
appear on device.
