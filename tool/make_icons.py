# Generates the launcher icons from icons/icon3_power.png (v2.2.0, liquid-glass power button).
#
# The source is a mockup: a translucent dark squircle over a blurred phone home screen. Nothing of the
# mockup background is used. Instead:
#   * background layer = one solid dark colour sampled from the squircle interior (median),
#   * foreground layer = the glass power glyph alone, extracted with "colour-to-alpha" against a smooth
#     colour field fitted to the squircle interior (so the glyph keeps its look when laid on the solid
#     colour), contrast-boosted, then scaled so the ring's outer edge sits at ~31dp of 108dp (fills the
#     66dp safe zone),
#   * monochrome (Android 13 themed icon) = vector power symbol (res/drawable/ic_launcher_monochrome.xml),
#   * legacy ic_launcher / ic_launcher_round = the same bg+fg composited and masked to a rounded square /
#     circle (no mockup pixels outside the glyph).
# Needs PIL + numpy.  Output preview: icons/launcher_preview.png
import os
from PIL import Image, ImageDraw, ImageFilter
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, 'icons/icon3_power.png')
RES = os.path.join(ROOT, 'android/app/src/main/res')
src = Image.open(SRC).convert('RGB')
a = np.asarray(src).astype(np.float64)
H, W = a.shape[:2]
yy, xx = np.mgrid[0:H, 0:W]

# squircle interior (measured on the 1024 mockup: edge ~103..921), keep away from its bright rim
X0, Y0, X1, Y1 = 150, 150, 875, 875
interior = (xx > X0) & (xx < X1) & (yy > Y0) & (yy < Y1)
lum = a.mean(axis=2)

# rough glyph region: bright/saturated pixels, dilated a lot -> exclude from bg sampling
sat = a.max(axis=2) - a.min(axis=2)
rough = ((lum > 110) | (sat > 90)) & interior & (np.hypot(xx - 512, yy - 512) < 345)
rough_img = Image.fromarray((rough * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(41))
rough = np.asarray(rough_img) > 0
ys, xs = np.where(rough)
gx0, gx1, gy0, gy1 = xs.min(), xs.max(), ys.min(), ys.max()
print('glyph rough bbox', gx0, gy0, gx1, gy1)
bgsel = interior & ~rough

# smooth bg field (quadratic fit per channel) for extraction
F = np.stack([np.ones_like(xx), xx, yy, xx * xx, yy * yy, xx * yy], -1).astype(np.float64)
F /= np.array([1, W, H, W * W, H * H, W * H])
coef = [np.linalg.lstsq(F[bgsel], a[..., c][bgsel], rcond=None)[0] for c in range(3)]
field = np.stack([F @ c for c in coef], -1)
solid = np.median(a[bgsel], axis=0)
print('solid bg colour', solid.round())

# colour-to-alpha against the local field
bgf = np.clip(field, 1, 254)
up = np.where(a > bgf, (a - bgf) / (255 - bgf), (bgf - a) / bgf)
alpha = up.max(axis=2)
alpha = np.clip((alpha - 0.06) / 0.94, 0, 1)          # drop the squircle's grain
alpha = alpha ** 0.8                                    # contrast boost: denser glass
safe = np.clip(alpha, 1e-3, 1)[..., None]
col = np.clip(bgf + (a - bgf) / safe, 0, 255)
# a touch brighter + more saturated so it reads on small launchers
m = col.mean(axis=2, keepdims=True)
col = np.clip((m + (col - m) * 1.15) * 1.08, 0, 255)
# limit to the glyph (feathered disc around it) - nothing from the squircle edge
cx, cy = (gx0 + gx1) / 2, (gy0 + gy1) / 2
R = max(gx1 - gx0, gy1 - gy0) / 2
disc = np.clip((R + 10 - np.hypot(xx - cx, yy - cy)) / 25.0, 0, 1)
alpha *= disc
alpha[alpha < 0.02] = 0
fg = np.dstack([col, alpha * 255]).astype(np.uint8)
fgimg = Image.fromarray(fg, 'RGBA')

# tight bbox of the real glyph (bright glass, not its glow) to size it
core = ((lum > 120) | (sat > 110)) & interior & (np.hypot(xx - 512, yy - 512) < 345)
core = np.asarray(Image.fromarray((core * 255).astype(np.uint8)).filter(ImageFilter.MinFilter(5))) > 0
ys, xs = np.where(core)
bx0, bx1, by0, by1 = xs.min(), xs.max(), ys.min(), ys.max()
print('glyph bbox', bx0, by0, bx1, by1)
gcx, gcy = (bx0 + bx1) / 2, (by0 + by1) / 2
half = max(bx1 - bx0, by1 - by0) / 2

N = 432                      # 108dp @ xxxhdpi
TARGET = 31 / 108 * N        # glyph half-size: 31dp -> 62dp of the 66dp safe zone
scale = TARGET / half
crop_half = half + 60        # keep the glow
box = (int(gcx - crop_half), int(gcy - crop_half), int(gcx + crop_half), int(gcy + crop_half))
fgc = fgimg.crop(box)
size = int(round(fgc.width * scale))
fgN = Image.new('RGBA', (N, N), (0, 0, 0, 0))
fgN.alpha_composite(fgc.resize((size, size), Image.LANCZOS), ((N - size) // 2, (N - size) // 2))

# background: solid squircle colour (very slight top-left sheen keeps the glass feel)
bgc = tuple(int(v) for v in solid)
bgimg = Image.new('RGB', (N, N), bgc)
sheen = Image.new('L', (N, N), 0)
ImageDraw.Draw(sheen).ellipse((-N * 0.4, -N * 0.6, N * 0.9, N * 0.42), fill=16)
sheen = sheen.filter(ImageFilter.GaussianBlur(40))
bgimg = Image.composite(Image.new('RGB', (N, N), (255, 255, 255)), bgimg, sheen)

dens = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}
for d, f in dens.items():
    os.makedirs(f'{RES}/mipmap-{d}', exist_ok=True)
    s = int(108 * f)
    bgimg.resize((s, s), Image.LANCZOS).save(f'{RES}/mipmap-{d}/ic_launcher_background.png')
    fgN.resize((s, s), Image.LANCZOS).save(f'{RES}/mipmap-{d}/ic_launcher_foreground.png')

full = bgimg.convert('RGBA')
full.alpha_composite(fgN)
vis = (N - N * 72 / 108) / 2  # visible 72dp of the 108dp canvas
visible = full.crop((int(vis), int(vis), int(N - vis), int(N - vis)))   # 288 px


def shaped(img, shape, out):
    ss = 4 * out
    m = Image.new('L', (ss, ss), 0)
    dr = ImageDraw.Draw(m)
    if shape == 'circle':
        dr.ellipse((0, 0, ss - 1, ss - 1), fill=255)
    else:
        dr.rounded_rectangle((0, 0, ss - 1, ss - 1), radius=int(ss * 0.22), fill=255)
    o = img.resize((out, out), Image.LANCZOS).convert('RGBA')
    o.putalpha(m.resize((out, out), Image.LANCZOS))
    return o


# legacy (pre-O) icons: rounded square / circle with ~4% margin
for d, f in dens.items():
    s = int(48 * f)
    inner = int(round(s * 0.92))
    for name, shape in (('ic_launcher', 'square'), ('ic_launcher_round', 'circle')):
        c = Image.new('RGBA', (s, s), (0, 0, 0, 0))
        c.alpha_composite(shaped(visible, shape, inner), ((s - inner) // 2, (s - inner) // 2))
        c.save(f'{RES}/mipmap-{d}/{name}.png')

# monochrome themed icon (vector): big power symbol
with open(f'{RES}/drawable/ic_launcher_monochrome.xml', 'w') as fh:
    fh.write('''<?xml version="1.0" encoding="utf-8"?>
<!-- Themed (monochrome) icon, Android 13+: power symbol filling the 66dp safe zone. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp" android:height="108dp"
    android:viewportWidth="108" android:viewportHeight="108">
    <path android:fillColor="#00000000" android:strokeColor="#FFFFFFFF" android:strokeWidth="6.5"
        android:strokeLineCap="round"
        android:pathData="M38.57,36.39 A24,24 0 1,0 69.43,36.39" />
    <path android:fillColor="#00000000" android:strokeColor="#FFFFFFFF" android:strokeWidth="6.5"
        android:strokeLineCap="round"
        android:pathData="M54,27 L54,52" />
</vector>
''')

# store-style 512 icon + in-app About icon asset
shaped(visible, 'square', 512).save(os.path.join(ROOT, 'icon-512.png'))
os.makedirs(os.path.join(ROOT, 'assets/images'), exist_ok=True)
shaped(visible, 'square', 192).save(os.path.join(ROOT, 'assets/images/app_icon.png'))

# preview: circle mask, squircle mask, legacy, themed - on a light and a dark launcher strip
prev = Image.new('RGB', (4 * 230 + 50, 2 * 250 + 30), (245, 246, 250))
ImageDraw.Draw(prev).rectangle((0, 265, prev.width, prev.height), fill=(28, 30, 38))
mono = Image.new('RGBA', (N, N), (0, 0, 0, 0))
md = ImageDraw.Draw(mono)
k = N / 108
md.arc(((54 - 24) * k, (54 - 24) * k, (54 + 24) * k, (54 + 24) * k), start=-50, end=230, fill=(60, 50, 120, 255), width=int(6.5 * k))
md.line((54 * k, 27 * k, 54 * k, 52 * k), fill=(60, 50, 120, 255), width=int(6.5 * k))
themed = Image.new('RGBA', (N, N), (226, 222, 255, 255))
themed.alpha_composite(mono)
themed_vis = themed.crop((int(vis), int(vis), int(N - vis), int(N - vis)))
items = [shaped(visible, 'circle', 200), shaped(visible, 'square', 200),
         Image.open(f'{RES}/mipmap-xxxhdpi/ic_launcher.png').resize((200, 200), Image.LANCZOS),
         shaped(themed_vis, 'circle', 200)]
for row, y in ((0, 30), (1, 295)):
    for i, it in enumerate(items):
        prev.paste(it, (25 + i * 230, y), it)
# real-size check: 48dp icons at 2.75x (132 px) and 1x (48 px) on both strips
strip = Image.new('RGB', (prev.width, 170), (245, 246, 250))
ImageDraw.Draw(strip).rectangle((prev.width // 2, 0, prev.width, 170), fill=(28, 30, 38))
for j, x in enumerate((20, prev.width // 2 + 20)):
    a1 = shaped(visible, 'circle', 132); strip.paste(a1, (x, 19), a1)
    a2 = shaped(visible, 'square', 132); strip.paste(a2, (x + 150, 19), a2)
    a3 = shaped(visible, 'circle', 48); strip.paste(a3, (x + 300, 61), a3)
    a4 = shaped(visible, 'square', 48); strip.paste(a4, (x + 360, 61), a4)
full_prev = Image.new('RGB', (prev.width, prev.height + strip.height))
full_prev.paste(prev, (0, 0)); full_prev.paste(strip, (0, prev.height))
full_prev.save(os.path.join(ROOT, 'icons/launcher_preview.png'))
print('done')
