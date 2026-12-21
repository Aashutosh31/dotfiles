from pathlib import Path
import math,subprocess as sp
import argparse, re
parser=argparse.ArgumentParser(description="Render the transparent desktop HUD assets.")
parser.add_argument('--label',default='AASHUTOSH')
args=parser.parse_args()
if not re.fullmatch(r'[A-Za-z0-9_-]{1,10}',args.label):
    parser.error('Use 1–10 letters, digits, underscores or hyphens.')
tmp=Path(__file__).resolve().parent/'ui'
def render(svg,name):
    large=sp.check_output(['rsvg-convert','-z','2'],input=svg.encode())
    sp.run(['magick','png:-','-resize','50%','-strip',tmp/name],input=large,check=True)
c='#7eeaff'; v='#cb9aff'; white='#f5edff'; muted='#bcafd9'
a=['''<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="1920" height="1080" font-family="JetBrainsMono Nerd Font" stroke-linecap="round" stroke-linejoin="round">
<defs>
<linearGradient id="surface" x2="0.2" y2="1"><stop stop-color="#100e31" stop-opacity=".89"/><stop offset="1" stop-color="#0c0826" stop-opacity=".68"/></linearGradient>
<linearGradient id="edge"><stop stop-color="#77deff"/><stop offset=".22" stop-color="#b677ff"/><stop offset=".71" stop-color="#8858da"/><stop offset="1" stop-color="#8bdbff"/></linearGradient>
<linearGradient id="active"><stop stop-color="#904bdb" stop-opacity=".54"/><stop offset="1" stop-color="#282052" stop-opacity=".2"/></linearGradient>
<radialGradient id="dial"><stop stop-color="#36175a"/><stop offset=".5" stop-color="#0b0825" stop-opacity=".9"/><stop offset=".85" stop-color="#181044" stop-opacity=".45"/><stop offset="1" stop-color="#260c46" stop-opacity="0"/></radialGradient>
<radialGradient id="shade"><stop stop-color="#09051e" stop-opacity="0"/><stop offset=".65" stop-color="#08041f" stop-opacity=".04"/><stop offset="1" stop-color="#08051e" stop-opacity=".48"/></radialGradient>
<clipPath id="album"><rect x="1571" y="415" width="72" height="72" rx="8"/></clipPath>
</defs>''']
e=a.append
def line(d,col=v,w=1,op=1):e(f'<path d="{d}" fill="none" stroke="{col}" stroke-width="{w}" opacity="{op}"/>')
def rect(x,y,w,h,col,r=0,stroke="none",op=1):e(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{col}" stroke="{stroke}" opacity="{op}"/>')
def dot(x,y,r,col):e(f'<circle cx="{x}" cy="{y}" r="{r}" fill="{col}"/>')
def text(x,y,t,size=16,col=white,anchor='start',space=0):
    e(f'<text x="{x}" y="{y}" font-size="{size}" fill="{col}" text-anchor="{anchor}" letter-spacing="{space}">{t}</text>')
def icon(x,y,t,size=20,col=v):text(x,y,t,size,col,'middle')
def panel(x,y,w,h):
    e(f'<path d="M{x+16} {y}h{w-32}l16 16v{h-32}l-16 16H{x+16}l-16 -16V{y+16}Z" fill="url(#surface)" stroke="#9670d0" stroke-opacity=".56"/>')
    line(f'M{x} {y+34}v-18l16 -16h38',c,1.4,.89)
    line(f'M{x+w} {y+h-34}v18l-16 16h-38',v,1.4,.84)
    line(f'M{x+66} {y}h22',v,2)
rect(0,0,1920,1080,'url(#shade)')
for x,s in [(0,1),(1920,-1)]:
    e(f'<g transform="translate({x} 0) scale({s} 1)">')
    line('M22 308V80L39 63H383L400 80H557L574 63H707M22 870V505M22 934V1036L42 1056H392L407 1041H585L600 1056H876','url(#edge)',1,.46)
    line('M22 114V80L39 63H99M432 80H492M688 63H700M22 997V1036L42 1056H102M425 1041H490M828 1056H858',c,1.4,.9)
    line('M141 63H175M530 1041H574M22 584V656',v,1.8,.8)
    line('M374 293H428L492 229H640L674 195H828',v,1,.35)
    line('M553 229h42M701 195h54',c,1,.85)
    dot(428,293,2.1,c); dot(674,195,2,c)
    e('</g>')
panel(55,121,319,317)
text(86,155,'QUICK ACCESS',14,c,space=2.6)
for i in range(3):line(f'M{313+i*7} 154l5 -10',v,1.5,1-i*.25)
line('M80 171H349','#5d497d',1,.75)
for i,(name,glyph) in enumerate([('Files','󰉋'),('Browser','󰖟'),('Terminal',''),('Projects','󰳐'),('Settings','')]):
    y=204+i*47
    if not i:
        rect(71,y-21,287,42,'url(#active)',8,'#966dd2')
        rect(74,y-12,2,24,c,1)
    icon(101,y+6,glyph,20,c if not i else v)
    text(131,y+6,name,17,white if not i else '#dfd5f6')
    text(332,y+5,'›',20,c if not i else '#998cb8','middle')
panel(1546,121,319,239)
dot(1576,150,4,c);text(1591,155,'SYSTEM STATUS',14,c,space=2.1)
line('M1571 171H1840','#5d497d',1,.75)
for i,label in enumerate(['CPU','MEMORY','DISK','BATTERY']):
    y=199+43*i
    text(1572,y,label,13,white,space=1.4)
panel(1546,382,319,135)
text(1572,405,'NOW PLAYING',12,c,space=2.1)
e('<g transform="translate(960 195)">')
dot(0,0,157,'url(#dial)')
def pt(r,n):return f'{r*math.cos(math.radians(n)):.2f} {r*math.sin(math.radians(n)):.2f}'
def arc(r,n,m,col,w,op=1):line(f'M{pt(r,n)}A{r} {r} 0 0 1 {pt(r,m)}',col,w,op)
ring_start=len(a)
for j in range(0,360,3):
    line('M'+pt(116,j)+'L'+pt(109 if j%15==0 else 113,j),c if j%15==0 else v,1,.89 if j%15==0 else .5)
def save_ring(name):
    parts=a[ring_start:]
    del a[ring_start:]
    render(a[0].replace('1920','276').replace('1080','276')+'<g transform="translate(138 138)">'+''.join(parts)+'</g></svg>',name)
save_ring('ticks.png')
for j in range(0,360,90):
    for r,start,end,col,sw,op in [(131,12,54,v,1,.6),(123,3,87,'#9964e6',1,.7),(123,28,65,c,1.35,.95),(102,5,68,'#8b31ff',11,.21),(102,5,68,'#cf82ff',4,1),(102,5,68,'#f7dbff',1.6,1),(102,73,77,v,4,1),(102,82,84,v,4,1),(91,38,105,'#9574f1',1.6,.92),(80,4,86,c,1.25,.95)]:
        arc(r,j+start,j+end,col,sw,op)
    line('M'+pt(119,j)+'L'+pt(134,j),c,1.9)
    dot(*map(float,pt(123,j+6).split()),1.7,c)
save_ring('arcs.png')
e('<path transform="translate(0 -9) scale(.72)" d="M0 -58L55 44H34L0 -22L-22 21H6L15 37H-29L-33 44H-55Z" fill="#eed8ff"/>')
text(1,50,args.label.upper(),12,white,'middle',2.8)
e('</g>')
rect(601,340,718,56,'#10092c',26,'url(#edge)',.93)
rect(598,337,724,62,'none',29,'#cf8aff',.36)
icon(638,374,'',19,c)
line('M1250 357v22','#705193')
for i,(t,g) in enumerate([('Music',''),('GitHub',''),('Code',''),('AI','󰚩'),('Downloads','')]):
    x=578+156*i
    panel(x,668,140,78)
    icon(x+70,702,g,22,c if i==2 else '#e6c3ff')
    text(x+70,729,t,14,white,'middle')
for i in range(-19,20):
    h=1+math.exp(-i*i/55)*(7+5*math.cos(i*1.91))
    line(f'M{960+4*i} {1056-h}v{2*h}',c if abs(i)<7 else v,1.6)
e('</svg>')
render('\n'.join(a),'desktop-ui.png')
sp.run(['magick',tmp/'desktop-ui.png','-crop','276x276+822+57','+repage',tmp/'arcs.png','-composite','-resize','144x144','-strip',tmp/'art.png'],check=True)
