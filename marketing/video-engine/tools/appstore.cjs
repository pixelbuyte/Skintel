// Renders the App Store screenshots in appstore.html at every required iPhone size.
//   node tools/appstore.cjs <engine dir> <out dir>
// Sizes (Apple, portrait): 6.9" 1320x2868, 6.5" 1284x2778, 6.1" 1206x2622. PNG, no alpha.
const { chromium } = require('playwright');
const { execFileSync } = require('child_process');
const fs = require('fs');
const [,, dir, out] = process.argv;
const SIZES = [['6.9in', 1320, 2868], ['6.5in', 1284, 2778], ['6.1in', 1206, 2622]];
(async () => {
  const b = await chromium.launch();
  for (const [name, w, h] of SIZES) {
    fs.mkdirSync(`${out}/${name}`, { recursive: true });
    const p = await b.newPage({ ignoreHTTPSErrors: true, viewport: { width: w / 3, height: h / 3 }, deviceScaleFactor: 3 });
    p.on('pageerror', (e) => console.log('ERR', e.message));
    await p.goto(`file://${dir}/appstore.html`, { waitUntil: 'networkidle' });
    await p.evaluate(() => window.ready);
    for (let i = 0; i < 6; i++) {
      await p.evaluate((i) => window.renderShot(i), i);
      await p.waitForTimeout(250);
      const raw = `${out}/${name}/raw-${i + 1}.png`, file = `${out}/${name}/skinstel-${name}-${i + 1}.png`;
      await p.screenshot({ path: raw });
      // App Store Connect rejects alpha: flatten to RGB.
      execFileSync('ffmpeg', ['-loglevel', 'error', '-y', '-i', raw, '-pix_fmt', 'rgb24', file]);
      fs.unlinkSync(raw);
    }
    await p.close();
  }
  await b.close();
})();
