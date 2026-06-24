#!/usr/bin/env python3
import math
import os
import struct
import sys
import zlib


ICON_FILES = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]


def clamp(value, lower, upper):
    return max(lower, min(upper, value))


def mix(a, b, t):
    return int(round(a + (b - a) * t))


def rounded_rect_alpha(px, py, x, y, w, h, r):
    cx = clamp(px, x + r, x + w - r)
    cy = clamp(py, y + r, y + h - r)
    d = math.hypot(px - cx, py - cy)
    return clamp(r + 0.5 - d, 0.0, 1.0)


def over(dst, src):
    sr, sg, sb, sa = src
    if sa <= 0:
        return dst
    dr, dg, db, da = dst
    sa_f = sa / 255.0
    da_f = da / 255.0
    out_a = sa_f + da_f * (1.0 - sa_f)
    if out_a <= 0:
        return (0, 0, 0, 0)
    out_r = (sr * sa_f + dr * da_f * (1.0 - sa_f)) / out_a
    out_g = (sg * sa_f + dg * da_f * (1.0 - sa_f)) / out_a
    out_b = (sb * sa_f + db * da_f * (1.0 - sa_f)) / out_a
    return (int(out_r), int(out_g), int(out_b), int(out_a * 255))


def fill_rounded_rect(buf, size, rect, radius, color):
    x, y, w, h = rect
    min_x = max(0, int(math.floor(x - 1)))
    max_x = min(size, int(math.ceil(x + w + 1)))
    min_y = max(0, int(math.floor(y - 1)))
    max_y = min(size, int(math.ceil(y + h + 1)))

    for py in range(min_y, max_y):
        for px in range(min_x, max_x):
            alpha = rounded_rect_alpha(px + 0.5, py + 0.5, x, y, w, h, radius)
            if alpha <= 0:
                continue
            r, g, b, a = color
            idx = py * size + px
            buf[idx] = over(buf[idx], (r, g, b, int(a * alpha)))


def draw_icon(size):
    buf = [(0, 0, 0, 0)] * (size * size)

    pad = size * 0.075
    bg_rect = (pad, pad, size - pad * 2, size - pad * 2)
    fill_rounded_rect(buf, size, bg_rect, size * 0.22, (22, 25, 29, 255))

    for y in range(size):
        t = y / max(size - 1, 1)
        for x in range(size):
            idx = y * size + x
            r, g, b, a = buf[idx]
            if a == 0:
                continue
            tint = (mix(42, 18, t), mix(47, 26, t), mix(54, 34, t), a)
            buf[idx] = tint

    track_w = size * 0.26
    track_h = size * 0.72
    track_x = (size - track_w) / 2
    track_y = (size - track_h) / 2
    fill_rounded_rect(buf, size, (track_x, track_y, track_w, track_h), size * 0.07, (88, 93, 101, 170))

    inner_pad = size * 0.035
    inner_x = track_x + inner_pad
    inner_w = track_w - inner_pad * 2
    segment_gap = size * 0.018
    segment_h = (track_h - inner_pad * 2 - segment_gap * 2) / 3

    colors = [
        (255, 69, 58, 255),
        (255, 214, 10, 255),
        (48, 209, 88, 255),
    ]

    for i, color in enumerate(colors):
        y = track_y + inner_pad + i * (segment_h + segment_gap)
        fill_rounded_rect(buf, size, (inner_x, y, inner_w, segment_h), size * 0.035, color)

    return buf


def write_png(path, size, pixels):
    raw_rows = []
    for y in range(size):
        row = bytearray([0])
        for x in range(size):
            row.extend(pixels[y * size + x])
        raw_rows.append(bytes(row))

    raw = b"".join(raw_rows)

    def chunk(kind, data):
        return (
            struct.pack(">I", len(data)) +
            kind +
            data +
            struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
        )

    png = (
        b"\x89PNG\r\n\x1a\n" +
        chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)) +
        chunk(b"IDAT", zlib.compress(raw, 9)) +
        chunk(b"IEND", b"")
    )

    with open(path, "wb") as f:
        f.write(png)


def main():
    if len(sys.argv) != 2:
        print("usage: generate_icon.py <AppIcon.iconset>", file=sys.stderr)
        return 2

    iconset_dir = sys.argv[1]
    os.makedirs(iconset_dir, exist_ok=True)

    for filename, size in ICON_FILES:
        pixels = draw_icon(size)
        write_png(os.path.join(iconset_dir, filename), size, pixels)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
