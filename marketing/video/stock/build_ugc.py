#!/usr/bin/env python3
"""Faceless "text + routine" UGC: a Higgsfield clip of hands doing skincare (Grok Imagine Lite, 9:16)
with one block of TikTok-style text, then the app's own screen recording and a comment CTA.

    CHROME_PATH=... python3 stock/build_ugc.py

    out/ugc-<name>.mp4         the clip's own sound (cream, water, room), then a soft pop on the app
    out/ugc-<name>-silent.mp4  no sound, for a trending sound added in the app

Why this format: DarkUGC ranks "Text + get ready" top for skincare apps (Thea "run it through thea
first" 7.1M at 16.8% engagement; Skan 6.4M and 2.1M with the "yesss girl" list). Those are real
creators; ours shows hands only, so no AI person is presented as a customer. Clips live in
stock/cache/ugc/ (gitignored). Captions come from ugc.html (render-alpha.mjs ugc <name>).
"""
import re, subprocess, sys
import sfx
from build_stock import HERE, OUT, VIDEO, run

SRC = HERE / 'cache' / 'ugc'
ENC = ['-c:v', 'libx264', '-preset', 'slow', '-crf', 18, '-pix_fmt', 'yuv420p']
CLIP_LEN, SCREEN_LEN = 5.5, 4.0
# name: (Higgsfield clip, clip start, app screen render, screen start, screen speed)
UGC = {
    'yes-girl': ('cream.mp4', 0.2, 'scan', 4.2, 1.2),          # cream on cheek → reading ingredients → verdict
    'damaged': ('shelf.mp4', 0.2, 'triggers', 4.4, 1.0),       # picking through bottles → Triggers
    'twice-a-day': ('wash.mp4', 0.2, 'triggers', 4.8, 1.0),    # face wash → what the bad days share
}

def build(name):
    clip, cs, screen, ss, speed = UGC[name]
    if not (SRC / clip).exists():
        raise SystemExit(f'missing {SRC / clip}')
    run('node', VIDEO / 'render-alpha.mjs', 'ugc', name)
    fc = (f'[0:v]scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,setsar=1,fps=30[a];'
          f'[1:v]setpts=(PTS-STARTPTS)/{speed},fps=30,scale=-2:1920,setsar=1,pad=1080:1920:(ow-iw)/2:0:black[b];'
          f'[a][b]concat=n=2:v=1:a=0[cut];[2:v]setpts=PTS-STARTPTS[cap];'
          f'[cut][cap]overlay=0:0:eof_action=pass,format=yuv420p[v]')
    ins = ['-ss', cs, '-t', CLIP_LEN, '-i', SRC / clip,
           '-ss', ss, '-t', SCREEN_LEN * speed, '-i', OUT / f'skintel-f-{screen}-screen.mp4',
           '-i', OUT / f'ugc-f{name}.mov']
    silent = OUT / f'ugc-{name}-silent.mp4'
    run('ffmpeg', '-y', '-v', 'error', *ins, '-filter_complex', fc, '-map', '[v]', *ENC, '-movflags', '+faststart', silent)
    total = CLIP_LEN + SCREEN_LEN
    pop = sfx.make(OUT / 'sfx')['pop']
    ms = int(CLIP_LEN * 1000)
    # The clip's own sound under the text, faded out at the cut; a pop as the app appears.
    afc = (f'[1:a]atrim=0:{CLIP_LEN},asetpts=PTS-STARTPTS,aresample=48000,afade=t=out:st={CLIP_LEN - 0.3}:d=0.3,apad[c];'
           f'[2:a]aresample=48000,volume=1.2,adelay={ms}|{ms},apad[p];'
           f'[c][p]amix=inputs=2:normalize=0,acompressor=threshold=-26dB:ratio=6:attack=5:release=120,aformat=channel_layouts=stereo,atrim=0:{total}[au]')
    run('ffmpeg', '-y', '-v', 'error', '-i', silent, '-ss', cs, '-i', SRC / clip, '-i', pop, '-filter_complex', afc,
        '-map', '0:v', '-map', '[au]', '-c:v', 'copy', '-c:a', 'aac', '-b:a', '160k', '-shortest', '-movflags', '+faststart',
        OUT / f'ugc-{name}.tmp.mp4')
    # Second pass: the clips' room sound is quiet, so bring the whole cut to TikTok loudness (-14 LUFS).
    tmp = OUT / f'ugc-{name}.tmp.mp4'
    meter = subprocess.run(['ffmpeg', '-nostats', '-i', tmp, '-af', 'ebur128', '-f', 'null', '-'], capture_output=True, text=True).stderr
    gain = -14 - float(re.findall(r'I:\s+(-?[\d.]+) LUFS', meter)[-1])
    run('ffmpeg', '-y', '-v', 'error', '-i', tmp, '-af', f'volume={gain:.1f}dB,alimiter=limit=0.79:level=false',
        '-c:v', 'copy', '-c:a', 'aac', '-b:a', '160k', '-movflags', '+faststart', OUT / f'ugc-{name}.mp4')
    tmp.unlink()
    print('→', OUT / f'ugc-{name}.mp4', silent, flush=True)

if __name__ == '__main__':
    for n in [n for n in UGC if not sys.argv[1:] or n in sys.argv[1:]]:
        build(n)
