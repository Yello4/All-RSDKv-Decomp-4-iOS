#!/usr/bin/env python3
"""Original replacement art for the ManiaTouchControls mod (All RSDK iOS).

The mod's own sprite sheet comes without a license, so the app does not ship it. This script draws a new,
simple geometric sheet (circles, a plus-shaped d-pad, arrows) and writes:
  TouchControls.gif  256x256 indexed sprite sheet
  TouchControls.bin  RSDKv5 animation file (animations DPad, DPad-Highlight, Arrows; the frame IDs and pivots the
                     mod's code expects)
  ../../launcher/MTCArt.h  both files as byte arrays; the launcher writes them into
                     Games/<game>/mods/ManiaTouchControls/Data/Sprites/Global/ when they are missing.
RSDKv5 draws sprites with the game's palette, not the GIF's; the indices used are Sonic Mania's global palette
slots (1 black, 32 dark grey, 34/35 blue grey, 41 off-white, 47 yellow). Drop the original mod's Data folder into
the mod folder to use its art instead.
Run: python3 tools/mtc-art/make_art.py   (needs Pillow)
"""
import os, struct
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
T, BLACK, DARK, BLUE1, BLUE2, WHITE, YELLOW = 0, 1, 32, 34, 35, 41, 47
W = H = 256
img = Image.new('P', (W, H), T)
pal = [0] * 768
for i, c in {T: (255, 0, 255), BLACK: (0, 0, 0), DARK: (40, 32, 40), BLUE1: (72, 72, 104), BLUE2: (88, 112, 144),
             WHITE: (240, 240, 240), YELLOW: (240, 240, 0)}.items():
    pal[i * 3:i * 3 + 3] = c
img.putpalette(pal)
d = ImageDraw.Draw(img)

frames = {}  # (anim, frame) -> (x, y, w, h, px, py)

def disc(x, y, size, fill, outline=BLACK, inner=None):
    d.ellipse([x, y, x + size - 1, y + size - 1], fill=outline)
    d.ellipse([x + 1, y + 1, x + size - 2, y + size - 2], fill=fill)
    if inner is not None:
        d.ellipse([x + 4, y + 4, x + size - 5, y + size - 5], outline=inner)

def tri(points, fill):
    d.polygon(points, fill=fill)

def arm(x, y, w, h, direction, fill, glyph):
    d.rectangle([x, y, x + w - 1, y + h - 1], fill=BLACK)
    d.rectangle([x + 1, y + 1, x + w - 2, y + h - 2], fill=fill)
    cx, cy = x + w // 2, y + h // 2
    s = 3
    if direction == 'L': tri([(cx - s, cy), (cx + s, cy - s), (cx + s, cy + s)], glyph)
    if direction == 'R': tri([(cx + s, cy), (cx - s, cy - s), (cx - s, cy + s)], glyph)
    if direction == 'U': tri([(cx, cy - s), (cx - s, cy + s), (cx + s, cy + s)], glyph)
    if direction == 'D': tri([(cx, cy + s), (cx - s, cy - s), (cx + s, cy - s)], glyph)

def plus_pad(ox, oy, fill, glyph):
    # 58x58 d-pad: ring + plus; arms in the same places the mod's overlay frames use
    disc(ox, oy, 58, DARK, BLACK, BLUE1)
    cx, cy = ox + 29, oy + 29
    arm(cx - 29 + 2, cy - 7, 23, 14, 'L', fill, glyph)
    arm(cx + 6 - 2, cy - 7, 23, 14, 'R', fill, glyph)
    arm(cx - 6, cy - 29 + 2, 12, 22, 'U', fill, glyph)
    arm(cx - 6, cy + 7 - 2, 12, 22, 'D', fill, glyph)
    d.rectangle([cx - 5, cy - 6, cx + 4, cy + 5], fill=fill)

def star(cx, cy, r, fill):
    import math
    pts = []
    for i in range(10):
        a = -math.pi / 2 + i * math.pi / 5
        rr = r if i % 2 == 0 else r * 0.45
        pts.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
    tri(pts, fill)

# ---- anim 0 "DPad" (idle) and anim 1 "DPad-Highlight" (pressed) ----
def pad_frames(anim, ox, oy, fill, glyph, ring_fill):
    # 0: full d-pad
    plus_pad(ox, oy, fill, glyph); frames[(anim, 0)] = (ox, oy, 58, 58, -29, -29)
    # 10: d-pad ring only (arms are drawn on top)
    if anim == 0:
        disc(ox, oy + 60, 58, ring_fill, BLACK, BLUE1)
        frames[(anim, 10)] = (ox, oy + 60, 58, 58, -29, -29)
    else:
        frames[(anim, 10)] = frames[(0, 10)]  # same ring when pressed
    # 1: jump button
    jx, jy = ox + 60, oy
    disc(jx, jy, 48, fill, BLACK, WHITE if anim == 0 else BLACK)
    tri([(jx + 24, jy + 12), (jx + 13, jy + 30), (jx + 35, jy + 30)], glyph)
    frames[(anim, 1)] = (jx, jy, 48, 48, -24, -24)
    # 2, 3, 4: small round buttons
    bx, by = ox + 110, oy
    for i, fid in enumerate((2, 3, 4)):
        y = by + i * 33
        disc(bx, y, 32, fill if anim else BLUE1, BLACK)
        if fid == 2: d.ellipse([bx + 11, y + 11, bx + 20, y + 20], fill=glyph)
        if fid == 3: star(bx + 16, y + 16, 10, glyph)
        if fid == 4:
            tri([(bx + 8, y + 16), (bx + 14, y + 10), (bx + 14, y + 22)], glyph)
            tri([(bx + 24, y + 16), (bx + 18, y + 10), (bx + 18, y + 22)], glyph)
        frames[(anim, fid)] = (bx, y, 32, 32, -16, -16)
    # 5: pause
    px_, py_ = ox + 60, oy + 50
    disc(px_, py_, 15, DARK, BLACK)
    d.rectangle([px_ + 4, py_ + 4, px_ + 5, py_ + 10], fill=WHITE)
    d.rectangle([px_ + 9, py_ + 4, px_ + 10, py_ + 10], fill=WHITE)
    frames[(anim, 5)] = (px_, py_, 15, 15, -7, -7)
    # 6..9 arms (left, right, up, down); pressed ones reach over the centre like the mod's
    ax, ay = ox + 60, oy + 67
    if anim == 0:
        arm(ax, ay, 23, 14, 'L', fill, glyph);       frames[(anim, 6)] = (ax, ay, 23, 14, -29, -7)
        arm(ax + 24, ay, 23, 14, 'R', fill, glyph);  frames[(anim, 7)] = (ax + 24, ay, 23, 14, 6, -7)
        arm(ax, ay + 15, 12, 22, 'U', fill, glyph);  frames[(anim, 8)] = (ax, ay + 15, 12, 22, -6, -29)
        arm(ax + 13, ay + 15, 12, 22, 'D', fill, glyph); frames[(anim, 9)] = (ax + 13, ay + 15, 12, 22, -6, 7)
    else:
        arm(ax, ay, 35, 14, 'L', fill, glyph);       frames[(anim, 6)] = (ax, ay, 35, 14, -29, -7)
        arm(ax, ay + 15, 35, 14, 'R', fill, glyph);  frames[(anim, 7)] = (ax, ay + 15, 35, 14, -6, -7)
        arm(ax, ay + 30, 12, 36, 'U', fill, glyph);  frames[(anim, 8)] = (ax, ay + 30, 12, 36, -6, -29)
        arm(ax + 13, ay + 30, 12, 36, 'D', fill, glyph); frames[(anim, 9)] = (ax + 13, ay + 30, 12, 36, -6, -7)
    # 11: centre
    cx_, cy_ = (ox + 86, oy + 82) if anim == 0 else (ax + 27, ay + 30)
    d.rectangle([cx_, cy_, cx_ + 11, cy_ + 13], fill=fill)
    d.line([cx_, cy_, cx_ + 11, cy_], fill=BLACK); d.line([cx_, cy_ + 13, cx_ + 11, cy_ + 13], fill=BLACK)
    frames[(anim, 11)] = (cx_, cy_, 12, 14, -6, -7)
    if anim == 1:
        # 12..15: diagonal markers
        for i, (dx, dy, pvx, pvy) in enumerate(((0, 0, -8, -9), (3, 0, 6, -9), (0, 3, -8, 7), (3, 3, 6, 7))):
            x, y = cx_ + 14 + dx, cy_ + dy
            d.rectangle([x, y, x + 1, y + 1], fill=YELLOW)
            frames[(anim, 12 + i)] = (x, y, 2, 2, pvx, pvy)

pad_frames(0, 1, 1, BLUE2, WHITE, DARK)
pad_frames(1, 1, 122, YELLOW, BLACK, DARK)  # pressed set below the idle one

# ---- anim 2 "Arrows" ----
def arrow(x, y, w, h, direction):
    if direction in 'UD':
        sx = x + w // 2
        head = [(sx, y + 1), (x + 1, y + h // 2), (x + w - 2, y + h // 2)] if direction == 'U' else \
               [(sx, y + h - 2), (x + 1, y + h // 2), (x + w - 2, y + h // 2)]
        stem = [sx - w // 6, y + h // 2, sx + w // 6, y + h - 4] if direction == 'U' else [sx - w // 6, y + 3, sx + w // 6, y + h // 2]
    else:
        sy = y + h // 2
        head = [(x + 1, sy), (x + w // 2, y + 1), (x + w // 2, y + h - 2)] if direction == 'L' else \
               [(x + w - 2, sy), (x + w // 2, y + 1), (x + w // 2, y + h - 2)]
        stem = [x + w // 2, sy - h // 6, x + w - 4, sy + h // 6] if direction == 'L' else [x + 3, sy - h // 6, x + w // 2, sy + h // 6]
    d.polygon(head, fill=WHITE, outline=BLACK)
    d.rectangle(stem, fill=WHITE, outline=BLACK)

ax, ay = 145, 1
arrow(ax, ay, 32, 64, 'U');        frames[(2, 0)] = (ax, ay, 32, 64, -16, -32)
arrow(ax + 33, ay, 32, 64, 'D');   frames[(2, 1)] = (ax + 33, ay, 32, 64, -16, -32)
arrow(ax, ay + 66, 64, 32, 'L');   frames[(2, 2)] = (ax, ay + 66, 64, 32, -32, -16)
arrow(ax, ay + 99, 64, 32, 'R');   frames[(2, 3)] = (ax, ay + 99, 64, 32, -32, -16)
sx = ax + 66
tri([(sx + 1, ay + 8), (sx + 7, ay + 1), (sx + 7, ay + 15)], WHITE);       frames[(2, 4)] = (sx, ay, 8, 16, -4, -8)
tri([(sx + 15, ay + 8), (sx + 9, ay + 1), (sx + 9, ay + 15)], WHITE);      frames[(2, 5)] = (sx + 8, ay, 8, 16, -4, -8)

gif_path = os.path.join(HERE, 'TouchControls.gif')
img.save(gif_path, transparency=0)

# ---- animation file ----
def rstr(s):
    b = s.encode() + b'\0'
    return bytes([len(b)]) + b

anims = [('DPad', 0, 12), ('DPad-Highlight', 1, 16), ('Arrows', 2, 6)]
out = bytearray(b'SPR\0')
out += struct.pack('<I', sum(n for _, _, n in anims))
out += bytes([1]) + rstr('Global/TouchControls.gif')
out += bytes([0])  # no hitboxes
out += struct.pack('<H', len(anims))
for name, a, n in anims:
    out += rstr(name) + struct.pack('<HhBB', n, 128, 0, 0)
    for f in range(n):
        x, y, w, h, px, py = frames[(a, f)]
        out += struct.pack('<BhHhhhhhh', 0, 256, 0, x, y, w, h, px, py)
bin_path = os.path.join(HERE, 'TouchControls.bin')
open(bin_path, 'wb').write(out)

def carray(name, data):
    lines = [', '.join('0x%02x' % b for b in data[i:i + 16]) for i in range(0, len(data), 16)]
    return 'static const unsigned char %s[%d] = {\n    %s\n};\n' % (name, len(data), ',\n    '.join(lines))

hdr = os.path.join(HERE, '..', '..', 'launcher', 'MTCArt.h')
with open(hdr, 'w') as f:
    f.write('// Generated by tools/mtc-art/make_art.py: original All RSDK art for the ManiaTouchControls mod (not the mod\'s own\n'
            '// sheet). The launcher writes these into Games/<game>/mods/ManiaTouchControls/Data/Sprites/Global/ when missing.\n'
            '#pragma once\n')
    f.write(carray('kMTCArtGif', open(gif_path, 'rb').read()))
    f.write(carray('kMTCArtBin', bytes(out)))
print('wrote', gif_path, bin_path, hdr)
