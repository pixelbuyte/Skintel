// Records appstore-preview.html as an App Store app preview: 886x1920, 30 fps, H.264 High
// (level 4.0, ~11 Mbps), stereo AAC 256 kbps at 48 kHz (silent track; Apple wants audio enabled).
//   node tools/appstore-preview.cjs <engine dir> <out.mp4>
const { chromium } = require('playwright');
const { spawn } = require('child_process');
const [,, dir, out] = process.argv;
(async () => {
  const b = await chromium.launch();
  const p = await b.newPage({ ignoreHTTPSErrors: true, viewport: { width: 886, height: 1920 }, deviceScaleFactor: 1 });
  p.on('pageerror', (e) => console.log('ERR', e.message));
  await p.goto(`file://${dir}/appstore-preview.html`, { waitUntil: 'networkidle' });
  await p.evaluate(() => window.ready);
  const dur = await p.evaluate(() => window.DUR), fps = 30;
  const ff = spawn('ffmpeg', ['-loglevel', 'error', '-y', '-f', 'image2pipe', '-framerate', String(fps), '-i', '-',
    '-f', 'lavfi', '-i', 'anullsrc=channel_layout=stereo:sample_rate=48000',
    '-c:v', 'libx264', '-profile:v', 'high', '-level', '4.0', '-pix_fmt', 'yuv420p', '-r', String(fps),
    '-b:v', '11M', '-maxrate', '12M', '-bufsize', '24M',
    '-c:a', 'aac', '-b:a', '256k', '-ar', '48000', '-ac', '2', '-shortest', '-movflags', '+faststart', out], { stdio: ['pipe', 'inherit', 'inherit'] });
  for (let i = 0; i < Math.round(dur * fps); i++) {
    await p.evaluate((t) => window.render(t), i / fps);
    ff.stdin.write(await p.screenshot({ type: 'jpeg', quality: 92 }));
  }
  ff.stdin.end();
  await new Promise((r) => ff.on('close', r));
  await b.close();
})();
