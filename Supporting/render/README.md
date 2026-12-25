# Design render

> **Current:** `compare.js` (the Quiet screens in `docs/design/quiet.png` and
> `docs/design/quiet/`, and the before-and-after board in `docs/design/compare.png`) and
> `make_icon.js` (the app icon and the Home tab's mark, both drawn from
> `pebble.js`). The other scripts reproduce earlier designs and are kept
> for reference only; `redesign.js` drew the design before Quiet and no
> longer runs against today's tokens.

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
