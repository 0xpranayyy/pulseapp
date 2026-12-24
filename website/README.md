# Pulse website

One page, built with Astro and no runtime dependencies. Use Node 24.

- `npm ci`, then `npm run dev` to work on it.
- `npm run snapshot` refreshes the saved prices in `src/data/markets.json`. Run it before a deploy.
- `npm run build` writes `dist/`; `npm run preview` serves it.
- Deploy: nothing to run. Vercel (project `pulse-website`) publishes https://www.pulseswipe.online from the default branch, so merging there updates the live site.

## How it works

- **The opening** (`src/scripts/scene.ts`) is the Pulse mark at full screen, cut at a real market's price. Dragging the line, or using the arrow keys on it, makes your own call. Scrolling folds it into the mark, then opens the mark into the app.
- **Prices** (`src/scripts/markets.ts`) come from Polymarket's public API in the visitor's browser and refresh every 15 seconds. Politics, wars and deaths are filtered out. If the API can't be reached, the saved prices stay, labelled with their date.
- **The practice trade** (`src/scripts/page.ts`) never leaves the browser: no wallet, no sign-in, no order.
- With Reduce Motion on, or without JavaScript, the opening is an ordinary page with the same words and pictures.

## Information pages

Terms, privacy, risks, fees, regions and the rest are Markdown files in `src/pages`. Change the `updated` date when you change the text. The footer and its links live in `src/links.ts`; add new pages to `public/sitemap.xml` too. The app's Legal page links to them.

## Before the App Store launch

- Have a lawyer read the Terms, Privacy Policy and Risks, and add the legal name and address of whoever runs Pulse, and the governing law.

- Set `APP_STORE` at the top of `src/pages/index.astro`; the buttons appear on their own.
- Check the rights for the fonts and for the people, teams and market pictures visible in the app screenshots in `public/app`.
