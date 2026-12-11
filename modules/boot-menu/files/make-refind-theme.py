#!/usr/bin/env python3
"""Draw the rEFInd theme (no image tools needed): a dark vertical gradient
background and soft rounded selection tiles, sized for 3:2 Surface panels."""
import os
import struct
import sys
import zlib


def png(path, w, h, pixel):
    rows = []
    for y in range(h):
        row = bytearray(b"\x00")
        for x in range(w):
            row += bytes(pixel(x, y))
        rows.append(bytes(row))
    raw = zlib.compress(b"".join(rows), 9)

    def chunk(t, d):
        c = struct.pack(">I", len(d)) + t + d
        return c + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n")
        f.write(chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)))
        f.write(chunk(b"IDAT", raw))
        f.write(chunk(b"IEND", b""))


def background(x, y, w=480, h=320):
    # top #1b2330 -> bottom #0b0e13 (scaled up by rEFInd: banner_scale fillscreen)
    t = y / (h - 1)
    top, bot = (0x1b, 0x23, 0x30), (0x0b, 0x0e, 0x13)
    return tuple(int(a + (b - a) * t) for a, b in zip(top, bot)) + (255,)


def tile(size, radius):
    def px(x, y):
        # rounded square, white at 18 % opacity
        cx = min(max(x, radius), size - 1 - radius)
        cy = min(max(y, radius), size - 1 - radius)
        d = ((x - cx) ** 2 + (y - cy) ** 2) ** 0.5
        a = max(0.0, min(1.0, radius - d + 0.5))
        return (255, 255, 255, int(46 * a))
    return px


out = sys.argv[1]
os.makedirs(out, exist_ok=True)
png(os.path.join(out, "background.png"), 480, 320, background)
png(os.path.join(out, "selection_big.png"), 288, 288, tile(288, 40))
png(os.path.join(out, "selection_small.png"), 128, 128, tile(128, 24))
