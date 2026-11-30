// App Store assets show no real (or AI-generated) person: swap the photo map that facescan2.js
// draws for the app's own 3D face model, with the same zone glows and labels. Load after facescan2.js.
(() => {
  const swap = (html, mode, zoom) => html.replace(
    /<img src="[^"]*" style="display:none"><canvas width="(\d+)" height="(\d+)" data-photo='([^']*)'><\/canvas>/g,
    (_, w, h, json) => {
      const o = JSON.parse(json);
      return faceCanvas(+w, +h, { mode, zoom, t: o.t || 0, yaw: (o.pan || 0) / 40, levels: o.levels || {},
        labels: (o.labels || []).map((l) => ({ zone: l.zone, title: l.title, value: l.value, side: l.side, y: l.y, alpha: l.alpha, hot: !l.clear })) });
    });
  const map = SCREENS.facemap2, sweep = SCREENS.sweep2;
  // The toggle reads 3D as the selected side, since that is what the map now shows.
  const to3D = (html) => html.replace('>Photo</span><span', '>@@3D@@</span><span').replace(/>3D<\/span>/, '>Photo</span>').replace('@@3D@@', '3D');
  SCREENS.facemap2 = (st) => to3D(swap(map(st), 'result', .3));
  SCREENS.sweep2 = (st) => swap(sweep(st), 'scan', .34);
})();
