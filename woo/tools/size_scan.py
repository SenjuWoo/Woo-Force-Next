"""Measure every roster character's on-screen size: fight height and select-screen portraits.

Per select.def character: localcoord, [Size] xscale/yscale (cns), stand sprite 0,0 axis (feet) height,
portraits 9000,0 (cell) and 9000,1 (big) sizes. Converted to the units the engine draws in:
  fight height (320-wide stage units) = axis_y(0,0) * yscale * 320 / localcoord_x
  select big portrait (motif px)      = h(9000,1) * p1.face.scale * motif_x / localcoord_x   (start.lua 725)
  select cell portrait (motif px)     = h(9000,0) * portrait.scale * motif_x / localcoord_x
Output: woo/roster/sizes.csv (+ the medians printed). Superseded by char_cache.py --measure
(woo/roster/char_cache.tsv), which select_order.py and the overlays use; kept for the extra portrait columns.

usage: python size_scan.py
"""
import csv
import re
import statistics
import struct
from pathlib import Path

import woolib
from woolib import ini, stand_sprite

ROOT = Path(__file__).resolve().parents[2]
MOTIF_X, FACE_SCALE, CELL_SCALE = 1280, 0.98, 0.18  # data/mugen1/system.def


def roster():
    return woolib.select_defs(ROOT / "data" / "select.def")


def sprite_dims(sff: Path, want):
    """{(g,n): (w, h, axis_x, axis_y)} for the wanted sprites (links resolved)."""
    b = sff.read_bytes()
    if b[:12] != b"ElecbyteSpr\0":
        return {}
    out = {}
    if b[15] == 1:
        nimg, off = struct.unpack("<II", b[20:28])
        subs = []
        for _ in range(nimg):
            if not off or off + 32 > len(b):
                break
            nxt, ln, ax, ay, g, n, link, same = struct.unpack("<IIhhHHHB", b[off:off + 19])
            if ln == 0 and link < len(subs):
                w, h = subs[link][0], subs[link][1]
            elif ln >= 12:
                x0, y0, x1, y1 = struct.unpack("<HHHH", b[off + 32 + 4:off + 32 + 12])
                w, h = x1 - x0 + 1, y1 - y0 + 1
            else:
                w = h = 0
            subs.append((w, h))
            if (g, n) in want and (g, n) not in out:
                out[(g, n)] = (w, h, ax, ay)
            off = nxt
    else:
        spo, nspr = struct.unpack("<II", b[36:44])
        for i in range(nspr):
            g, n, w, h, ax, ay = struct.unpack("<HHHHhh", b[spo + 28 * i:spo + 28 * i + 12])
            if (g, n) in want and (g, n) not in out:
                out[(g, n)] = (w, h, ax, ay)
    return out


def measure(def_rel: str):
    dp = ROOT / def_rel
    t = dp.read_bytes().decode("latin-1")
    info, files = ini(t, "info"), ini(t, "files")
    lc = re.findall(r"-?\d+", info.get("localcoord", "320,240"))
    lcx = int(lc[0]) if lc else 320
    xs = ys = 1.0
    cns = dp.parent / files.get("cns", "")
    if cns.is_file():
        size = ini(cns.read_bytes().decode("latin-1"), "size")
        for key in ("xscale", "yscale"):  # each on its own: a bad xscale must not leave yscale at 1.0
            try:
                v = float(re.findall(r"-?[\d.]+", size.get(key, "1"))[0])
            except (IndexError, ValueError):
                continue
            xs, ys = (v, ys) if key == "xscale" else (xs, v)
    sff = dp.parent / files.get("sprite", "")
    sg = stand_sprite(dp.parent / files.get("anim", ""))
    d = sprite_dims(sff, {sg, (9000, 0), (9000, 1)}) if sff.is_file() else {}
    stand = d.get(sg, (0, 0, 0, 0))
    big = d.get((9000, 1), (0, 0, 0, 0))
    cell = d.get((9000, 0), (0, 0, 0, 0))
    return {
        "def": def_rel, "localcoord": lcx, "xscale": xs, "yscale": ys, "pixel_scale": info.get("portraitscale", ""),
        "stand_spr": f"{sg[0]},{sg[1]}", "stand_axis_y": stand[3], "fight_h": round(stand[3] * ys * 320 / lcx, 1),
        "big_w": big[0], "big_h": big[1], "big_screen_h": round(big[1] * FACE_SCALE * MOTIF_X / lcx, 1),
        "big_screen_w": round(big[0] * FACE_SCALE * MOTIF_X / lcx, 1),
        "cell_w": cell[0], "cell_h": cell[1], "cell_screen_w": round(cell[0] * CELL_SCALE * MOTIF_X / lcx, 1),
    }


if __name__ == "__main__":
    rows = []
    for d in roster():
        try:
            rows.append(measure(d))
        except Exception as ex:  # noqa: BLE001 - report and continue
            print(d, "->", type(ex).__name__, ex)
    with open(ROOT / "woo" / "roster" / "sizes.csv", "w", newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=list(rows[0]))
        w.writeheader()
        w.writerows(rows)
    for k in ("fight_h", "big_screen_h", "big_screen_w", "cell_screen_w"):
        v = [r[k] for r in rows if r[k] > 0]
        q = statistics.quantiles(v, n=20)
        print(f"{k}: n={len(v)} median={statistics.median(v):.0f} p5={q[0]:.0f} p95={q[-1]:.0f} min={min(v):.0f} max={max(v):.0f}")
