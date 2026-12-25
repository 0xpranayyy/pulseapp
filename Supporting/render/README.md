# Design render

Drawings of Pulse's screens, made in a browser. They are for trying a design before
building it. **For the app as it is, see [the screens](../../docs/SCREENS.md).**

Two scripts still matter:

| Script | Makes |
|---|---|
| `make_icon.js` | The app icon and the Home tab's mark, both drawn from `pebble.js` |
| `pip-3d/render.js` | Every pose of Pip in `Assets.xcassets/Pip` |

The rest made the boards in [`docs/design/`](../../docs/design/README.md). They're kept
so a board can be traced back to how it was drawn, and may not run against today's colours.

A browser reproduction of Pulse's screens, used to review the design without
a Mac. **It is not the app** — it is HTML built from the same inputs the app
uses, so colour, type and proportion are faithful while behaviour is not.

It reads:

* Quiet's colours (ink, white, the dotted rule's grey, Yes green, No red),
  matching `PulseCore/.../Design/Brand.swift`,
* the bundled Allo faces (woff2 of the same instances the app ships as TTF),
* sizes and spacing copied from `Typography.swift`,
* live markets from the Gamma API and price history from the Data API.

## Running it

```sh
cd Supporting/render && SCALE=2 node compare.js
node make_icon.js
```

## What it cannot show

Liquid Glass. The browser's `backdrop-filter` is blur plus a wash, which is
the same idea, but iOS 26 adds specular edges and refraction that only
appear on device.
