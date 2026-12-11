#!/usr/bin/env python3
"""Draws the app icon and writes Resources/AppIcon.icns.

Only needed if you want to change the icon:  pip install cairocffi pillow
"""
import io
import math
import os

import cairocffi as cairo
from PIL import Image

S = 1024


def rounded(ctx, x, y, w, h, r):
    ctx.new_sub_path()
    ctx.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    ctx.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    ctx.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    ctx.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
    ctx.close_path()


surface = cairo.ImageSurface(cairo.FORMAT_ARGB32, S, S)
ctx = cairo.Context(surface)

# Background tile (macOS icon grid: 824 px tile inside a 1024 px canvas).
m, r = 100, 185
grad = cairo.LinearGradient(0, m, 0, S - m)
grad.add_color_stop_rgb(0, 0.16, 0.45, 0.96)
grad.add_color_stop_rgb(1, 0.07, 0.22, 0.62)
rounded(ctx, m, m, S - 2 * m, S - 2 * m, r)
ctx.set_source(grad)
ctx.fill()

# Open box.
bx, by, bw, bh = 262, 520, 500, 270
rounded(ctx, bx, by, bw, bh, 36)
ctx.set_source_rgb(0.97, 0.98, 1.0)
ctx.fill()
ctx.set_source_rgba(0.07, 0.22, 0.62, 0.35)
rounded(ctx, bx + 200, by + 60, 100, 34, 17)
ctx.fill()

# Box flaps.
ctx.set_source_rgb(0.84, 0.90, 1.0)
for pts in (((bx, by), (bx - 70, by - 90), (bx + 130, by - 90), (bx + 200, by)),
            ((bx + bw, by), (bx + bw + 70, by - 90), (bx + bw - 130, by - 90), (bx + bw - 200, by))):
    ctx.move_to(*pts[0])
    for p in pts[1:]:
        ctx.line_to(*p)
    ctx.close_path()
    ctx.fill()

# Arrow coming out of the box.
ctx.set_source_rgb(1, 1, 1)
ctx.set_line_width(64)
ctx.set_line_cap(cairo.LINE_CAP_ROUND)
ctx.set_line_join(cairo.LINE_JOIN_ROUND)
cx = S / 2
ctx.move_to(cx, 470)
ctx.line_to(cx, 235)
ctx.stroke()
ctx.move_to(cx - 105, 335)
ctx.line_to(cx, 230)
ctx.line_to(cx + 105, 335)
ctx.stroke()

png = io.BytesIO()
surface.write_to_png(png)
png.seek(0)
image = Image.open(png).convert("RGBA")

root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
image.save(os.path.join(root, "Resources", "AppIcon.icns"), format="ICNS",
           sizes=[(16, 16), (32, 32), (64, 64), (128, 128), (256, 256), (512, 512), (1024, 1024)])
image.resize((256, 256), Image.LANCZOS).save(os.path.join(root, "docs", "icon.png"))
print("wrote Resources/AppIcon.icns and docs/icon.png")
