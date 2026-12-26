# Pulse website

Built with Astro. The pages need no runtime dependencies; the web version of Pulse at `/trade` (`src/web`) uses lit-html, and loads the Polymarket and Privy kits only to sign in and trade. Those are pinned to exact versions because they sign orders. Use Node 24. `vercel.json` sets the security headers; a new outside service must be added to its `connect-src`.

- `npm ci`, then `npm run dev` to work on it.
- `npm run snapshot` refreshes the saved prices in `src/data/markets.json`. Run it before a deploy.
- `npm run build` writes `dist/`; `npm run preview` serves it.
- Deploy: nothing to run. Vercel (project `pulse-website`) publishes https://www.pulseswipe.online from the default branch, so merging there updates the live site.

## How it works

- **The opening** (`src/scripts/scene.ts`) is the Pulse mark at full screen, cut at a real market's price. Dragging the line, or using the arrow keys on it, makes your own call. Scrolling folds it into the mark, then opens the mark into the app.
- **The film** (`src/scripts/film.ts`) is `public/pulse.mp4`, with a lighter `pulse-small.mp4` for phones and `film.webp` as its cover. Nothing downloads until someone presses play. To change the film, replace all three.
- **The desk** (`src/scripts/page.ts`, `chart.ts`) is a working market screen: a list, a chart of the market's own price history, and a practice ticket that prints a receipt. It never leaves the browser: no wallet, no sign-in, no order.
- **Games** (`src/scripts/games.ts`, `tones.ts`) are live matches, split between the team colours at the odds. The section stays hidden when there are fewer than three.
- **The header** (`src/scripts/nav.ts`) takes the colour of the section under it, from each section's `data-ground`.
- **Prices** (`src/scripts/markets.ts`) come from Polymarket's public API in the visitor's browser and refresh every 15 seconds. Politics, wars and deaths are filtered out. If the API can't be reached, the saved prices stay, labelled with their date.
- With Reduce Motion on, or without JavaScript, the opening is an ordinary page with the same words and pictures.

## Information pages

Terms, privacy, risks, fees, regions and the rest are Markdown files in `src/pages`. Change the `updated` date when you change the text. The fee is stated only on `/fees`, never on the homepage. The footer and its links live in `src/links.ts`; add new pages to `public/sitemap.xml` too. The app's Legal page links to them.

## Before the App Store launch

- Have a lawyer read the Terms, Privacy Policy and Risks, and add the legal name and address of whoever runs Pulse, and the governing law.

- Set `APP_STORE` in `src/links.ts`; every button follows.
- Check the rights for the fonts and for the people, teams and market pictures visible in the app screenshots in `public/app`.
- Trading at `/trade` is off unless the site is built with `PUBLIC_TRADING=1`. Before turning it on: deploy the relay (its `WEB_ORIGINS` lists this site) and buy, sell and cancel once with a small amount.
