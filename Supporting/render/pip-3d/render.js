// Renders Pip's poses to transparent PNGs.
//   node render.js                     every pose at 1024px into $OUT (default ./out)
//   POSES=hello,idle SIZE=512 node render.js
//   LAYERS=1 also writes body-only and eyes-only layers for idle, happy, sleeping
const http = require('http');
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const ROOT = __dirname;
const OUT = process.env.OUT || path.join(ROOT, 'out');
const SIZE = +(process.env.SIZE || 1024);
const ALL = ['idle', 'hello', 'thinking', 'celebrate', 'oops', 'sleeping', 'reading', 'pointing',
  'peeking', 'sitting', 'jumping', 'shrug', 'heart', 'watching', 'waiting', 'trophy', 'call'];
const POSES = process.env.POSES ? process.env.POSES.split(',') : ALL;

const types = { '.html': 'text/html', '.js': 'text/javascript', '.json': 'application/json' };
const server = http.createServer((req, res) => {
  const file = path.join(ROOT, decodeURIComponent(req.url.split('?')[0]));
  if (!file.startsWith(ROOT) || !fs.existsSync(file)) { res.writeHead(404); return res.end(); }
  res.writeHead(200, { 'Content-Type': types[path.extname(file)] || 'application/octet-stream' });
  fs.createReadStream(file).pipe(res);
});

(async () => {
  await new Promise((r) => server.listen(0, r));
  const port = server.address().port;
  fs.mkdirSync(OUT, { recursive: true });
  const browser = await chromium.launch({ args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'] });
  const page = await browser.newPage({ viewport: { width: SIZE, height: SIZE } });
  page.on('pageerror', (e) => console.error('page error:', e.message));
  const jobs = POSES.map((p) => ({ pose: p, layer: 'all', name: p }));
  if (process.env.LAYERS) {
    for (const p of ['idle', 'sleeping', 'celebrate']) {
      jobs.push({ pose: p, layer: 'body', name: `${p}-body` }, { pose: p, layer: 'eyes', name: `${p}-eyes` });
    }
  }
  for (const j of jobs) {
    const extra = process.env.VIEW ? `&view=${process.env.VIEW}` : '';
    const eyes = process.env.EYES ? '&eyes='+process.env.EYES : '';
    const bg = (process.env.BG ? `&bg=${encodeURIComponent(process.env.BG)}` : '') + (process.env.CHAR ? `&char=${process.env.CHAR}` : '') + (process.env.CLEAN ? '&clean=1' : '') + (process.env.NOFLOOR ? '&floor=0' : '');
    await page.goto(`http://127.0.0.1:${port}/scene.html?pose=${j.pose}&size=${SIZE}&layer=${j.layer}${extra}${bg}${eyes}`);
    await page.waitForFunction(() => window.__done === true, null, { timeout: 120000 });
    await page.screenshot({ path: path.join(OUT, `${j.name}.png`), omitBackground: !process.env.BG });
    console.log('rendered', j.name);
  }
  await browser.close();
  server.close();
})();
