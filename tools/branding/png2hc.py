"""Turn the CalicOS logo into Calico C pixel data in the 16 CalicOS colours.

    python tools/branding/png2hc.py          writes src/System/Settings/Logo.HC

Each picture is an array of strings, one per row, one character per pixel: '0'-'9', 'A'-'F' for
the colour number, '.' for transparent. LogoDraw (in the generated file) plots it. Colours are
matched to the logo's own inks (charcoal, burnt orange, cream), not the nearest of all
16, so the picture keeps its look.
"""
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / 'branding' / 'calicos-logo.png'
OUT = ROOT / "src/System/Settings" / 'Logo.HC'

#Logo ink -> CalicOS colour number (BLACK 0, BROWN 6, WHITE 15)
INKS = [((43, 43, 46), 0), ((196, 98, 45), 6), ((255, 252, 245), 15)]  #pink ears: cream (pink specks at edges otherwise)

def rows(im, w, h):
    im = im.resize((w, h), Image.LANCZOS)
    out = []
    for y in range(h):
        r = ''
        for x in range(w):
            p = im.getpixel((x, y))
            if p[3] < 128:
                r += '.'
            else:
                c = min(INKS, key=lambda k: sum((p[i] - k[0][i]) ** 2 for i in range(3)))[1]
                r += '0123456789ABCDEF'[c]
        out.append(r)
    return out

def arr(name, rs):
    return 'U8 *%s[%d]={\n%s};\n' % (name, len(rs), ',\n'.join('"%s"' % r for r in rs))

im = Image.open(SRC).convert('RGBA')
cats = im.crop((300, 50, 1760, 1130))		#the two cats, without the lettering
big_w = 160; big_h = round(big_w * im.height / im.width)
ico_w = 54; ico_h = round(ico_w * cats.height / cats.width)
text = '''//Logo.HC - the CalicOS logo. Made by tools/branding/png2hc.py from branding/calicos-logo.png:
//do not edit, run that again. One string per row, one character per pixel: a colour number
//in hex, or '.' for transparent.

#define LOGO_W %d
#define LOGO_H %d
#define LOGO_ICO_W %d
#define LOGO_ICO_H %d

%s
%s
public U0 LogoDraw(CDC *dc,U8 **pic,I64 w,I64 h,I64 x,I64 y)
{//Plot a picture made by png2hc.py with its top left corner at x,y.
  I64 i,j,c;
  U8 *r;
  for (j=0;j<h;j++) {
    r=pic[j];
    for (i=0;i<w;i++) {
      c=r[i];
      if (c!='.') {
	if (c>='A')
	  dc->color=c-'A'+10;
	else
	  dc->color=c-'0';
	GrPlot(dc,x+i,y+j);
      }
    }
  }
}
''' % (big_w, big_h, ico_w, ico_h, arr('logo_big', rows(im, big_w, big_h)), arr('logo_ico', rows(cats, ico_w, ico_h)))
OUT.write_text(text, newline='\n')
print(OUT, big_w, big_h, ico_w, ico_h)
