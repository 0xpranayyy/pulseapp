// Renders the Pulse trailer frame by frame and encodes it with its score.
//
//   node render.js                 full film, 60 fps, docs/design/trailer/pulse-trailer.mp4
//   STILLS=5,11,24 node render.js  a few stills to check composition
//   CUT=vertical node render.js    the 9:16 cut, docs/design/trailer/pulse-trailer-vertical.mp4
//
// Every frame is a pure function of time (window.render(t)), so the film
// is identical on every run and never drops a frame.
const { chromium } = require('playwright');
const { execFileSync, spawn } = require('child_process');
const path = require('path');
const fs = require('fs');

const FPS = Number(process.env.FPS || 60);
const VERTICAL = process.env.CUT === 'vertical';
const OUT = process.env.OUT || path.join(__dirname, '..', '..', 'docs', 'design', 'trailer', VERTICAL ? 'pulse-trailer-vertical.mp4' : 'pulse-trailer.mp4');
const TMP = process.env.TMP_DIR || path.join(__dirname, '.build');
const CUES = path.join(__dirname, VERTICAL ? 'cues-vertical.json' : 'cues.json');
const HTML = VERTICAL ? 'trailer-vertical.html' : 'trailer.html';
const SIZE = VERTICAL ? { width: 1080, height: 1920 } : { width: 1920, height: 1080 };
const cues = JSON.parse(fs.readFileSync(CUES));

(async () => {
  fs.mkdirSync(TMP, { recursive: true });
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: SIZE, deviceScaleFactor: 1 });
  await page.goto('file://' + path.join(__dirname, HTML));
  await page.evaluate(() => window.ready);

  if (process.env.STILLS) {
    for (const s of process.env.STILLS.split(',').map(Number)) {
      await page.evaluate(([t, f]) => window.render(t, f), [s, Math.round(s * FPS)]);
      await page.screenshot({ path: path.join(TMP, `${VERTICAL ? 'v' : ''}still-${s.toFixed(1).padStart(5, '0')}.png`) });
    }
    await browser.close();
    return;
  }

  // Score first, so the encoder can mux it in one pass.
  const wav = path.join(TMP, 'score.wav');
  execFileSync('python3', [path.join(__dirname, 'score.py'), wav, CUES], { stdio: 'inherit' });

  const frames = Math.round(cues.duration * FPS);
  const ff = spawn('ffmpeg', [
    '-y', '-loglevel', 'error',
    '-f', 'image2pipe', '-framerate', String(FPS), '-c:v', 'mjpeg', '-i', '-',
    '-i', wav,
    '-c:v', 'libx264', '-preset', 'slow', '-crf', '17', '-pix_fmt', 'yuv420p',
    '-tune', 'film', '-movflags', '+faststart',
    '-c:a', 'aac', '-b:a', '256k', '-shortest', OUT,
  ], { stdio: ['pipe', 'inherit', 'inherit'] });

  const started = Date.now();
  for (let f = 0; f < frames; f++) {
    await page.evaluate(([t, fr]) => window.render(t, fr), [f / FPS, f]);
    const buf = await page.screenshot({ type: 'jpeg', quality: 95 });
    if (!ff.stdin.write(buf)) await new Promise((r) => ff.stdin.once('drain', r));
    if (f % 300 === 0) console.log(`frame ${f}/${frames} · ${((Date.now() - started) / 1000).toFixed(0)}s`);
  }
  ff.stdin.end();
  await new Promise((r) => ff.on('close', r));
  await browser.close();
  console.log('wrote', OUT);
})();
