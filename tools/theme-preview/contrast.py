from PIL import Image
import os,unicodedata,sys
os.chdir(sys.argv[1])
files={unicodedata.normalize("NFC",f):f for f in os.listdir(".")}
def lum(c):
    def f(v):
        v/=255; return v/12.92 if v<=0.03928 else ((v+0.055)/1.055)**2.4
    r,g,b=c[:3]; return 0.2126*f(r)+0.7152*f(g)+0.0722*f(b)
def cr(a,b):
    la,lb=lum(a),lum(b); return (max(la,lb)+0.05)/(min(la,lb)+0.05)
def mix(fg,a,bg): return tuple(fg[i]*a+bg[i]*(1-a) for i in range(3))
H=lambda h:((h>>16)&255,(h>>8)&255,h&255)
R=lambda r,g,b:(r*255,g*255,b*255)
W=(255,255,255)
T={
"Midnight Glass":[(W,1),(W,.62),(W,.64)],
"Frosted Light":[(R(.08,.10,.14),1),(R(.22,.26,.34),.92),(R(.22,.26,.34),.92)],
"Obsidian Neon":[(W,1),(W,.58),(W,.64)],
"Warm Amber":[(W,1),(W,.58),(W,.64)],
"Pure Minimal":[(W,1),(W,.58),(W,.64)],
"Bong Lab":[(H(0xE7E7ED),1),(H(0xB4B4C0),1),(H(0xB4B4C0),1)],
"Night Pastel":[(H(0xF1F0F7),1),(H(0xCFCDE0),.82),(H(0xCFCDE0),.85)],
"Lavender Milk":[(H(0x2B2342),1),(H(0x4C4366),1),(H(0x4C4366),1)],
"Mint Soda":[(H(0x12302A),1),(H(0x34524A),1),(H(0x34524A),1)],
"Peach Cream":[(H(0x3A2418),1),(H(0x5C4033),1),(H(0x5C4033),1)],
"Editorial Paper":[(R(.12,.09,.07),1),(H(0x5A4A3E),1),(H(0x5A4A3E),1)],
"Terminal":[(R(.76,.95,.83),1),(R(.76,.95,.83),.68),(R(.76,.95,.83),.70)],
}
print("테마 | 바탕화면 | 투명도 | 제목 | 보조 | 창 제목")
for op in (94,50):
  for i,(name,cols) in enumerate(T.items()):
    for wp in ("밝은","어두운"):
      f=files[f"{i+1:02d} {name} {wp} 바탕 {op}.png"]
      bg=Image.open(f).convert("RGB").getpixel((700,150))
      vals=[cr(mix(c,a,bg),bg) for c,a in cols]
      print(f"{name} | {wp} | {op}% | "+" | ".join(f"{v:.1f}" for v in vals)+("" if min(vals)>=4.5 else "  <4.5"))
