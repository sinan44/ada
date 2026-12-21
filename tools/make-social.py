#!/usr/bin/env python3
"""Sosyal önizleme görseli (1280x640): python3 tools/make-social.py"""
from PIL import Image, ImageDraw, ImageFont, ImageFilter
W,H=1280,640
bg=Image.new("RGB",(W,H),(10,10,14)); px=bg.load()
for y in range(H):
    for x in range(W):
        t=x/W; px[x,y]=(int(10+18*t),int(10+8*t),int(14+40*(1-t)*(y/H+.3)))
glow=Image.new("RGB",(W,H),(0,0,0)); d=ImageDraw.Draw(glow)
d.ellipse((380,-260,900,160),fill=(70,60,190)); glow=glow.filter(ImageFilter.GaussianBlur(120))
bg=Image.blend(bg,Image.eval(glow,lambda v:v),0.0); bg=Image.composite(glow,bg,Image.new("L",(W,H),70))
d=ImageDraw.Draw(bg)
# çentik + ada hapı
d.rounded_rectangle((470,0,810,26),radius=13,fill=(0,0,0))
d.rounded_rectangle((330,26,950,92),radius=33,fill=(0,0,0),outline=(110,90,255),width=3)
def font(s,b=True):
    for p in ["/System/Library/Fonts/SFNS.ttf","/System/Library/Fonts/Helvetica.ttc"]:
        try: return ImageFont.truetype(p,s)
        except: pass
    return ImageFont.load_default()
cols=[(120,170,255),(255,255,255),(255,150,90),(90,220,150),(255,200,80),(200,140,255),(255,255,255),(140,200,255)]
for i,c in enumerate(cols): d.rounded_rectangle((372+i*68,41,372+i*68+36,77),radius=10,outline=c,width=3)
icon=Image.open("assets/icon.png").convert("RGBA").resize((170,170))
bg.paste(icon,(555,170),icon)
d=ImageDraw.Draw(bg)
def center(t,y,f,c):
    w=d.textlength(t,font=f); d.text(((W-w)/2,y),t,font=f,fill=c)
center("Ada",360,font(96),(255,255,255))
center("A small island that lives under your Mac's notch",490,font(36),(190,190,215))
center("Clipboard · AI · Screenshots · Shortcuts  —  macOS · Swift · Local",545,font(26),(130,130,160))
bg.save("docs/img/social-preview.png")
