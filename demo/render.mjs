#!/usr/bin/env node
// Render how-it-works.html to an MP4 (or to stills / a contact sheet) with headless Chrome + ffmpeg.
//
// Run it from a scratch folder that has puppeteer-core installed (pnpm add puppeteer-core):
//   node /path/to/demo/render.mjs                         -> how-it-works.mp4 next to the html
//   node /path/to/demo/render.mjs --contact 24            -> contact sheet + 24 stills in ./contact
//   node /path/to/demo/render.mjs --stills 3,12.5,30      -> those moments as PNGs in ./stills
// Options: --out FILE  --fps 30  --jobs 4  --crf 24  --keep (keep the frame folder)
//          --chrome PATH  --ffmpeg PATH  --work DIR (frames, profile; default: current folder)
import { createRequire } from 'node:module';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const args = process.argv.slice(2);
const opt = (name, def) => { const i = args.indexOf('--' + name); return i < 0 ? def : (args[i + 1] && !args[i + 1].startsWith('--') ? args[i + 1] : true); };

const work = path.resolve(opt('work', process.cwd()));
const html = path.join(here, 'how-it-works.html');
const out = path.resolve(opt('out', path.join(here, 'how-it-works.mp4')));
const fps = +opt('fps', 30);
const jobs = +opt('jobs', 4);
const crf = String(opt('crf', 24));
const chrome = opt('chrome', '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome');
const ffmpeg = opt('ffmpeg', fs.existsSync('/opt/homebrew/bin/ffmpeg') ? '/opt/homebrew/bin/ffmpeg' : 'ffmpeg');

const require = createRequire(path.join(work, 'noop.js'));
let puppeteer;
try { puppeteer = require('puppeteer-core'); }
catch { console.error(`puppeteer-core not found under ${work}/node_modules. Run: pnpm add puppeteer-core (in ${work})`); process.exit(1); }

function ff(argv) {
  const r = spawnSync(ffmpeg, ['-hide_banner', '-loglevel', 'error', '-y', ...argv], { stdio: 'inherit' });
  if (r.status !== 0) throw new Error('ffmpeg failed: ' + argv.join(' '));
}

const profile = fs.mkdtempSync(path.join(work, 'chrome-profile-'));
let browser, pid;
const killChrome = () => { if (pid) { try { process.kill(pid, 0); process.kill(pid, 'SIGKILL'); } catch {} } };
process.on('exit', killChrome);
process.on('SIGINT', () => process.exit(130));
process.on('SIGTERM', () => process.exit(143));

try {
  browser = await puppeteer.launch({
    executablePath: chrome,
    headless: true,
    userDataDir: profile,
    args: ['--hide-scrollbars', '--force-color-profile=srgb', '--no-first-run', '--no-default-browser-check', '--disable-extensions'],
    defaultViewport: { width: 1920, height: 1080, deviceScaleFactor: 1 }
  });
  pid = browser.process()?.pid;
  console.log(`chrome pid ${pid}, profile ${profile}`);

  const url = pathToFileURL(html).href + '?render=1';
  const openPage = async () => {
    const page = await browser.newPage();
    page.on('pageerror', e => console.error('page error: ' + e.message));
    page.on('console', m => { if (m.type() === 'error') console.error('console: ' + m.text()); });
    await page.goto(url, { waitUntil: 'load' });
    await page.waitForFunction('window.READY === true');
    return page;
  };
  const shoot = async (page, t, file) => {
    await page.evaluate(x => window.seek(x), t);
    await page.screenshot({ path: file, type: 'png', clip: { x: 0, y: 0, width: 1920, height: 1080 } });
  };
  const runAll = async (list) => { // list of [t, file]
    const pages = await Promise.all(Array.from({ length: Math.min(jobs, list.length) }, openPage));
    let next = 0, done = 0;
    await Promise.all(pages.map(async page => {
      while (next < list.length) {
        const [t, file] = list[next++];
        await shoot(page, t, file);
        if (++done % 150 === 0) console.log(`${done}/${list.length}`);
      }
    }));
  };
  const probe = await openPage();
  const D = await probe.evaluate(() => window.DURATION);
  await probe.close();

  if (opt('stills')) {
    const dir = path.join(work, 'stills'); fs.mkdirSync(dir, { recursive: true });
    const ts = String(opt('stills')).split(',').map(Number);
    await runAll(ts.map(t => [t, path.join(dir, `t${t.toFixed(2).padStart(6, '0')}.png`)]));
    console.log('stills in ' + dir);
  } else if (opt('contact')) {
    const n = +opt('contact', 24);
    const dir = path.join(work, 'contact'); fs.mkdirSync(dir, { recursive: true });
    const list = Array.from({ length: n }, (_, i) => { const t = (i + .5) * D / n; return [t, path.join(dir, `c${String(i).padStart(3, '0')}.png`)]; });
    await runAll(list);
    fs.writeFileSync(path.join(dir, 'times.txt'), list.map(([t, f]) => `${path.basename(f)}\t${t.toFixed(2)}`).join('\n') + '\n');
    ff(['-i', path.join(dir, 'c%03d.png'), '-vf', `scale=480:-1,tile=4x${Math.ceil(n / 4)}:padding=8:margin=8:color=white`, '-frames:v', '1', '-update', '1', path.join(dir, 'sheet.png')]);
    console.log('contact sheet ' + path.join(dir, 'sheet.png'));
  } else {
    const dir = path.join(work, 'frames'); fs.rmSync(dir, { recursive: true, force: true }); fs.mkdirSync(dir, { recursive: true });
    const N = Math.round(D * fps);
    await runAll(Array.from({ length: N }, (_, f) => [f / fps, path.join(dir, `f${String(f).padStart(5, '0')}.png`)]));
    await browser.close(); browser = null;
    ff(['-framerate', String(fps), '-i', path.join(dir, 'f%05d.png'), '-c:v', 'libx264', '-preset', 'slow', '-tune', 'animation', '-crf', crf,
        '-pix_fmt', 'yuv420p', '-movflags', '+faststart', '-an', out]);
    if (!opt('keep')) fs.rmSync(dir, { recursive: true, force: true });
    console.log('wrote ' + out);
  }
} finally {
  if (browser) { try { await browser.close(); } catch {} }
  killChrome();
  fs.rmSync(profile, { recursive: true, force: true });
}
