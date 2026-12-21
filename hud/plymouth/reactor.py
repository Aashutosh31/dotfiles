"""Render just the background. Plymouth owns the unlock field and progress."""
from pathlib import Path
import subprocess as sp
import math
import argparse
from xml.sax.saxutils import escape

here = Path(__file__).resolve().parent
ui = here / 'art'
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--label', default='OMARCHY', help='up to 16 characters, visible before login')
parser.add_argument('--wallpaper', type=Path, default=here.parents[1]/'wallpapers/wallhaven.png')
parser.add_argument('--output', type=Path, default=here/'build')
args = parser.parse_args()
if not args.label.isprintable() or len(args.label)>16:
    parser.error("use a short printable label")
wall = args.wallpaper.resolve(strict=True)
args.output.mkdir(parents=True, exist_ok=True)
for boot in (True, False):
    cy = 328 if boot else 465
    paths = []
    for i in (-1, 1):
        for j in (-1, 1):
            paths.append(f'<path d="M{960+i*188} {cy+j*205}h{i*22}v{-j*22}" stroke="#82e6ff" stroke-width="2" fill="none"/>')
    for i in range(-24,25):
        h = 1+math.exp(-i*i/109)*(8+6*math.sin(i*1.5))
        color = '#82e6ff' if abs(i)<6 else '#c59aff'
        paths.append(f'<path d="M{960+i*5} {cy+284-h}v{2*h}" stroke="{color}" stroke-width="2"/>')
    layer = f'''<svg xmlns="http://www.w3.org/2000/svg" width="1920" height="1080">
    <defs><radialGradient id="focus"><stop stop-color="#0b0924"/>
    <stop offset=".48" stop-color="#0b0924" stop-opacity=".88"/>
    <stop offset="1" stop-color="#0b0924" stop-opacity="0"/></radialGradient></defs>
    <rect width="1920" height="1080" fill="#06041c" opacity=".48"/>
    <circle cx="960" cy="{cy+72}" r="740" fill="url(#focus)"/>
    {''.join(paths)}
    <text x="965" y="{cy+245}" font-family="JetBrainsMono Nerd Font,monospace" font-size="38" font-weight="bold" letter-spacing="10" text-anchor="middle" fill="#f6edff">{escape(args.label)}</text>
    </svg>'''
    overlay = sp.check_output(['rsvg-convert'],input=layer.encode())
    cmd = ['magick',wall,'-resize','1920x1080^','-gravity','center','-extent','1920x1080',
           '-blur','0x3','-gravity','NorthWest','png:-','-composite']
    for ring in ('core','outer','inner'):
        cmd += [ui/(ring+'.png'),'-geometry',f'+760+{cy-200}','-composite']
    out = args.output/('wallpaper.png' if boot else 'shutdown.png')
    sp.run(cmd+['-strip','PNG24:'+str(out)],input=overlay,check=True)
    print(out)
