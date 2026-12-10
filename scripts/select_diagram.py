#!/usr/bin/env python3
# Draws pics/select-m.svg: how M mode builds a selection, step by step.
import sys
ACC = "#3B82F6"
rows = [  # keys, selected set, cursor, picked, caption
    (["M"], {4}, 4, False, "start at photo 4"),
    (["→", "→", "→"], {4, 5, 6, 7}, 7, False, "→ adds each photo it moves onto"),
    (["←"], {4, 5, 6, 7}, 6, False, "← only steps back"),
    (["Space"], {4, 5, 7}, 6, False, "Space takes 6 out"),
    (["→", "→"], {4, 5, 7, 8}, 8, False, "carry on: 7 stays, 8 is added"),
    (["P"], {4, 5, 7, 8}, 8, True, "pick all four at once"),
]
photos = list(range(3, 10))
skies = ["#F2B880", "#9CC3E6", "#C9A7E0", "#F4A3A8", "#A8D5BA", "#F6D18B", "#B4C7F0"]
hills = ["#7A4CC0", "#3E6FA8", "#5B4C9E", "#C2557A", "#3F8F6B", "#C98A2E", "#4D5FB0"]
W, top, rowH = 990, 22, 84
keyW, tileW, tileH, gap = 150, 64, 46, 10
x0 = 24 + keyW
H = top + rowH * len(rows) + 8
out = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" font-family="-apple-system, BlinkMacSystemFont, Helvetica, Arial, sans-serif">',
       f'<rect width="{W}" height="{H}" rx="14" fill="#1E2028"/>']
for r, (keys, sel, cur, picked, cap) in enumerate(rows):
    y = top + r * rowH
    # keys
    kx = 24
    for k in keys:
        kw = 16 + 9 * len(k) if len(k) > 1 else 30
        out.append(f'<rect x="{kx}" y="{y + 10}" width="{kw}" height="26" rx="6" fill="#3A3E4A" stroke="#555B6B"/>')
        out.append(f'<text x="{kx + kw / 2}" y="{y + 28}" fill="#F2F3F5" font-size="14" font-weight="600" text-anchor="middle">{k}</text>')
        kx += kw + 6
    for i, p in enumerate(photos):
        tx = x0 + i * (tileW + gap)
        on = p in sel
        if on:
            out.append(f'<rect x="{tx - 3}" y="{y - 3}" width="{tileW + 6}" height="{tileH + 6}" rx="7" fill="{ACC}" fill-opacity="0.28" stroke="{ACC}" stroke-width="2.5"/>')
        elif p == cur:
            out.append(f'<rect x="{tx - 3}" y="{y - 3}" width="{tileW + 6}" height="{tileH + 6}" rx="7" fill="none" stroke="{ACC}" stroke-width="2.5" stroke-dasharray="5 4"/>')
        op = "1" if on else "0.75" if p == cur else "0.5"
        out.append(f'<g opacity="{op}"><rect x="{tx}" y="{y}" width="{tileW}" height="{tileH}" rx="4" fill="{skies[i]}"/>'
                   f'<circle cx="{tx + 46}" cy="{y + 13}" r="6" fill="#FFF3D6"/>'
                   f'<path d="M{tx} {y + tileH} L{tx} {y + 32} L{tx + 20} {y + 18} L{tx + 36} {y + 30} L{tx + 48} {y + 22} L{tx + tileW} {y + 34} L{tx + tileW} {y + tileH} Z" fill="{hills[i]}"/></g>')
        out.append(f'<text x="{tx + tileW / 2}" y="{y + tileH + 17}" fill="#9AA0AE" font-size="11" text-anchor="middle">{p}</text>')
        if p == cur:
            out.append(f'<path d="M{tx + tileW / 2 - 6} {y + tileH + 30} l6 -6 l6 6 z" fill="#F2F3F5"/>')
        if picked and on:
            out.append(f'<rect x="{tx + 4}" y="{y + 4}" width="16" height="16" rx="4" fill="#000" fill-opacity="0.6"/>'
                       f'<path d="M{tx + 9} {y + 17} V{y + 7} H{tx + 16} L{tx + 14} {y + 9.5} L{tx + 16} {y + 12} H{tx + 10}" fill="#fff" stroke="#fff" stroke-width="1"/>')
    cx = x0 + len(photos) * (tileW + gap) + 8
    out.append(f'<text x="{cx}" y="{y + 28}" fill="#D5D8DF" font-size="13">{cap}</text>')
out.append('</svg>')
open(sys.argv[1], "w").write("\n".join(out))
