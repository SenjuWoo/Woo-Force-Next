"""Regressions for the 2026-12-04 tool audit, each reproduced on a synthetic install in a temporary folder.

The tools run as copies inside the temporary tree (their ROOT is their own location), so no file of the real
install is read or written. No engine runs: tools that would start one get a stub run_match.py.

  A1    roster_analyzer --only: exact match, merge into summary.csv, FAILED rows out of the index, exit codes
  side  woo.json sidecar merge (docs/CHARACTER-SIDECAR.md) and its file:key errors
  B1    CRLF writers (CR CR LF), sff1_fix keeping another tool's overlay, select.def write guard
  A3    select_order.py prerequisites
  B4    health_run.py closing an odd-sized screenshot; the PNG8/RLE8 decoders without deprecated Pillow calls

WOO_AUDIT_TOOLS=<folder> runs the same tests against another copy of woo/tools (used to show the defects on
the pre-fix tools).
"""
import csv
import io
import json
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
import warnings
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / "woo" / "tools"
SOURCE = Path(os.environ.get("WOO_AUDIT_TOOLS") or TOOLS)
sys.path.insert(0, str(TOOLS))
import woolib  # noqa: E402

try:
    from PIL import Image
except ImportError:  # the imaging checks need requirements.txt installed
    Image = None

CMD = '[Command]\nname = "a"\ncommand = x\ntime = 1\n[Statedef -1]\n[State -1, jab]\ntype = ChangeState\nvalue = 200\n' \
      'trigger1 = command = "a"\ntrigger1 = ctrl\n'
AIR = "[Begin Action 200]\nClsn2: 1\n Clsn2[0] = 0,0,10,-60\n200,0, 0,0, 3\nClsn1: 1\n Clsn1[0] = 10,-50,40,-40\n" \
      "200,1, 0,0, 4\n200,2, 0,0, 6\n"
SIDECAR = {
    "schema": 1, "tier": 6, "persona": "tactician", "series": "Original", "mode": "pilot",
    "lore": {"key": "Kiln", "groups": ["Ember Guild"], "partners": ["Ash"], "rivals": ["Frost"]},
    "lines": {"intro": ["The furnace is lit."], "partner": {"Ash": ["Together, Ash."]}},
    "clash": {"skills": [{"name": "Kiln Jab", "state": 200, "class": "normal", "coins": 1, "base": 4, "coin": 4,
                          "reach": 40, "kind": "blunt"}], "guard": 120, "resist": {"slash": 1.0, "blunt": 2.0}},
    "portrait_note": "kept under sidecar",
}


class Tree(unittest.TestCase):
    """A temporary install with copies of the tools."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        (self.root / "woo" / "tools").mkdir(parents=True)
        for p in SOURCE.iterdir():
            if p.suffix in (".py", ".lua"):
                shutil.copyfile(p, self.root / "woo" / "tools" / p.name)
        if not (self.root / "woo" / "tools" / "woolib.py").exists():  # pre-fix tools: helpers they never import
            shutil.copyfile(TOOLS / "woolib.py", self.root / "woo" / "tools" / "woolib.py")
        (self.root / "data").mkdir()
        (self.root / "woo" / "roster").mkdir()

    def write(self, rel, text, binary=False):
        p = self.root / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        if binary:
            p.write_bytes(text)
        else:
            p.write_text(text, encoding="utf-8", newline="")
        return p

    def tool(self, name, *args):
        env = dict(os.environ, PYTHONIOENCODING="utf-8")
        return subprocess.run([sys.executable, str(self.root / "woo" / "tools" / name), *args], cwd=self.root,
                              capture_output=True, text=True, encoding="utf-8", errors="replace", env=env, timeout=120)

    def char(self, folder, life=1000, extra_files=""):
        self.write(f"chars/{folder}/{folder}.def",
                   f'[Info]\nname = "{folder}"\n[Files]\ncmd = k.cmd\ncns = k.cns\nanim = k.air\n{extra_files}')
        self.write(f"chars/{folder}/k.cmd", CMD)
        self.write(f"chars/{folder}/k.cns", f"[Data]\nlife = {life}\nattack = 100\n[Statedef 200]\ntype = S\n"
                   "movetype = A\nanim = 200\nctrl = 0\n[State 200, hit]\ntype = HitDef\ntrigger1 = 1\ndamage = 30\n")
        self.write(f"chars/{folder}/k.air", AIR)


class RosterAnalyzer(Tree):
    """A1 + sidecar: one character registered without touching the other rows."""

    def setUp(self):
        super().setUp()
        for c in ("A", "Bee", "Cat", "Eel"):
            self.char(c)
        # Cat is routed to a chars_fix overlay, as setup_ikemen does for most of the real roster
        self.write("chars_fix/Cat/Cat.def", '; woo-overlay: cache\n[Info]\nname = "Cat"\n[Files]\n'
                   "cmd = ../../chars/Cat/k.cmd\ncns = ../../chars/Cat/k.cns\nanim = ../../chars/Cat/k.air\n")
        self.select(["A/A.def", "chars/Bee/Bee.def", "chars_fix/Cat/Cat.def", "chars/Eel/Eel.def", "randomselect"])
        self.write("woo/series.txt", "[order]\noriginal\n[defs]\noriginal = a, bee\nthis line has no equals sign\n")
        self.write("woo/lore.txt", "")
        self.write("woo/profiles.ini", "[analyzer]\nstrong_ai_ctrls = 12\n[override.a]\ntier = 2\npersona = brawler\n")
        self.summary = self.root / "woo" / "roster" / "summary.csv"
        self.failed = self.root / "woo" / "roster" / "summary_failed.csv"

    def select(self, entries):
        self.write("data/select.def", "[Characters]\n" + "\n".join(entries) + "\n[ExtraStages]\n")

    def analyze(self, *args):
        return self.tool("roster_analyzer.py", "--root", str(self.root), *args)

    def rows(self):
        with open(self.summary, encoding="utf-8", newline="") as f:
            return list(csv.DictReader(f))

    def profile(self, rel):
        return json.loads((self.root / "woo" / "roster" / "chars" / f"{woolib_slug(rel)}.json").read_text(encoding="utf-8"))

    def test_only_merges_one_row_and_matches_exactly(self):
        full = self.analyze()
        self.assertEqual(full.returncode, 0, full.stdout + full.stderr)
        self.assertIn("woo/series.txt:5:", full.stderr)  # the bad line is named, the roster still ran
        self.assertEqual([r["def"] for r in self.rows()],
                         ["chars/A/A.def", "chars/Bee/Bee.def", "chars_fix/Cat/Cat.def", "chars/Eel/Eel.def"])
        self.assertFalse(self.failed.exists())
        # an older index row: --only must copy it byte for byte
        raw = self.summary.read_bytes().replace(b"chars/Bee/Bee.def,Bee,", b"chars/Bee/Bee.def,\"Bee, older\",")
        self.summary.write_bytes(raw)
        profiles = {p.name: p.read_bytes() for p in (self.root / "woo/roster/chars").iterdir()}
        self.write("chars/A/k.cns", (self.root / "chars/A/k.cns").read_text().replace("life = 1000", "life = 1500"))

        result = self.analyze("--only", "A")  # "a" is in every "chars/" path: it must still mean folder A only
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        after = self.summary.read_bytes().split(b"\r\n")
        before = raw.split(b"\r\n")
        self.assertEqual(len(after), len(before))
        changed = [i for i, (x, y) in enumerate(zip(before, after)) if x != y]
        self.assertEqual(changed, [1], after)
        self.assertIn(b",1500,", after[1])
        for name, data in profiles.items():
            if not name.startswith("chars_2fa_2fa"):
                self.assertEqual((self.root / "woo/roster/chars" / name).read_bytes(), data, name)

        cat = self.analyze("--only", "chars/Cat/Cat.def")  # the chars/ path of an overlay-routed character
        self.assertEqual(cat.returncode, 0, cat.stdout + cat.stderr)
        self.assertEqual(len(self.rows()), 4)

        for query, near in (("Zebra", None), ("Be", "bee")):
            with self.subTest(query=query):
                kept = self.summary.read_bytes()
                miss = self.analyze("--only", query)
                self.assertEqual(miss.returncode, 2, miss.stdout + miss.stderr)
                self.assertIn("matches no character", miss.stderr)
                if near:
                    self.assertIn(near, miss.stderr)
                self.assertNotIn("Traceback", miss.stderr)
                self.assertEqual(self.summary.read_bytes(), kept)

    def test_only_inserts_a_new_character_in_select_order(self):
        self.assertEqual(self.analyze().returncode, 0)
        self.char("Dog")
        self.select(["A/A.def", "chars/Dog/Dog.def", "chars/Bee/Bee.def", "chars_fix/Cat/Cat.def", "chars/Eel/Eel.def"])
        result = self.analyze("--only", "Dog")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual([r["def"] for r in self.rows()],
                         ["chars/A/A.def", "chars/Dog/Dog.def", "chars/Bee/Bee.def", "chars_fix/Cat/Cat.def",
                          "chars/Eel/Eel.def"])

    def test_only_with_two_matches_names_both_and_changes_nothing(self):
        self.assertEqual(self.analyze().returncode, 0)
        (self.root / "chars/Pack/Eel").mkdir(parents=True)  # a second character in a folder called Eel
        for f in ("Eel.def", "k.cmd", "k.cns", "k.air"):
            shutil.copyfile(self.root / "chars/Eel" / f, self.root / "chars/Pack/Eel" / f)
        self.select(["A/A.def", "chars/Bee/Bee.def", "chars_fix/Cat/Cat.def", "chars/Eel/Eel.def", "Pack/Eel/Eel.def"])
        kept = self.summary.read_bytes()
        result = self.analyze("--only", "Eel")
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertIn("matches 2 characters", result.stderr)
        self.assertIn("chars/Pack/Eel/Eel.def", result.stderr)
        self.assertEqual(self.summary.read_bytes(), kept)
        self.assertEqual(self.analyze("--only", "chars/Pack/Eel/Eel.def").returncode, 0)
        self.assertEqual(len(self.rows()), 5)

    def test_failures_exit_nonzero_and_stay_out_of_the_index(self):
        self.write("woo/profiles.ini", "[analyzer]\n[override.eel]\npersona = zoner\ntier = high\n")
        self.select(["A/A.def", "chars/Bee/Bee.def", "chars/Gone/Gone.def", "chars/Eel/Eel.def"])
        self.write("chars/Bee/woo.json", '{"tier": 4, "lore": {"rivals": "frost"}}')
        result = self.analyze()
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        rows = self.rows()
        self.assertEqual([r["def"] for r in rows], ["chars/A/A.def"])
        self.assertTrue(all(r["display"] != "FAILED" and r["tier"].isdigit() for r in rows))
        with open(self.failed, encoding="utf-8", newline="") as f:
            failed = {r["def"]: r["error"] for r in csv.DictReader(f)}
        self.assertEqual(set(failed), {"chars/Bee/Bee.def", "chars/Gone/Gone.def", "chars/Eel/Eel.def"})
        self.assertIn("chars/Bee/woo.json: lore.rivals:", failed["chars/Bee/Bee.def"])
        self.assertIn("profiles.ini:4: [override.eel] tier = 'high'", failed["chars/Eel/Eel.def"])
        self.assertEqual(failed["chars/Gone/Gone.def"], "def not found")
        # fixing one character with --only clears its failure row and adds its index row
        (self.root / "chars/Bee/woo.json").unlink()
        fixed = self.analyze("--only", "Bee")
        self.assertEqual(fixed.returncode, 0, fixed.stdout + fixed.stderr)
        self.assertEqual([r["def"] for r in self.rows()], ["chars/A/A.def", "chars/Bee/Bee.def"])
        with open(self.failed, encoding="utf-8", newline="") as f:
            self.assertEqual({r["def"] for r in csv.DictReader(f)}, {"chars/Gone/Gone.def", "chars/Eel/Eel.def"})
        self.assertEqual(self.analyze("--only", "Gone").returncode, 1)

    def test_sidecar_wins_over_analyzer_and_overrides(self):
        self.write("chars/A/woo.json", json.dumps(SIDECAR))
        self.write("chars/Cat/woo.json", json.dumps({"tier": 5}))  # next to the original def of an overlay
        result = self.analyze()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        prof = self.profile("chars/A/A.def")
        self.assertEqual((prof["tier"], prof["persona"], prof["series"], prof["mode"]), (6, "tactician", "original", "pilot"))
        self.assertEqual(prof["lore"], {"key": "kiln", "groups": ["ember guild"], "partners": ["ash"], "rivals": ["frost"]})
        self.assertEqual(prof["lines"], {"intro": ["The furnace is lit."], "partner": {"ash": ["Together, Ash."]}})
        self.assertEqual(prof["clash"]["skills"][0]["name"], "Kiln Jab")
        self.assertEqual(prof["clash"]["resist"], {"slash": 1.0, "blunt": 2.0})
        self.assertEqual(prof["sidecar"], {"portrait_note": "kept under sidecar"})
        self.assertIn("identity", prof)
        self.assertEqual(self.rows()[0]["tier"], "6")
        self.assertEqual(self.profile("chars_fix/Cat/Cat.def")["tier"], 5)
        self.assertNotIn("lines", self.profile("chars/Bee/Bee.def"))
        for bad, key in (('{"tier": 9}', "tier"), ("{broken", "(file)"), ('{"persona": "ninja"}', "persona"),
                         ('{"clash": {"skills": [{"name": "x", "state": 1, "class": "normal", "coins": 9, "base": 1,'
                          ' "coin": 1, "reach": 1, "kind": "slash"}]}}', "clash.skills[0].coins")):
            with self.subTest(bad=bad):
                self.write("chars/A/woo.json", bad)
                result = self.analyze("--only", "A")
                self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
                self.assertIn(f"chars/A/woo.json: {key}:", result.stdout)


def woolib_slug(rel):
    sys.path.insert(0, str(TOOLS))
    import roster_analyzer
    return roster_analyzer.slug(rel)


def pcx(pixels, w, h, palette):
    head = bytearray(128)
    head[0:4] = bytes([10, 5, 1, 8])
    struct.pack_into("<HHHH", head, 4, 0, 0, w - 1, h - 1)
    struct.pack_into("<H", head, 66, w)
    head[65] = 1
    return bytes(head) + bytes(pixels) + b"\x0c" + palette


def sff1(subs):
    """subs: [(grp, img, data, link)] -> SFF v1 bytes."""
    out = bytearray(b"ElecbyteSpr\0" + bytes([0, 1, 0, 1]))
    out += struct.pack("<II", len(subs), 512).rjust(12, b"\0")
    out = out.ljust(512, b"\0")
    struct.pack_into("<II", out, 20, len(subs), 512)
    off = 512
    for i, (g, n, data, link) in enumerate(subs):
        nxt = off + 32 + len(data) if i < len(subs) - 1 else 0
        out += struct.pack("<IIhhHHHB", nxt, len(data), 0, 0, g, n, link, 0) + b"\0" * 13 + data
        off += 32 + len(data)
    return bytes(out)


class OverlayWriters(Tree):
    """B1: overlay defs keep CRLF and another tool's lines."""

    def test_sff1_fix_keeps_an_existing_overlay(self):
        pal = bytes(range(256)) * 3
        self.write("chars/Sff1/Sff1.def", "[Info]\r\nname = Sff1\r\n[Files]\r\nsprite = s.sff\r\ncns = states.cns\r\n"
                   "pal1 = s.act\r\n", )
        self.write("chars/Sff1/s.sff", sff1([(9000, 0, pcx([1, 2, 3, 4], 2, 2, pal), 0), (0, 0, b"", 0)]), binary=True)
        self.write("chars/Sff1/s.act", bytes(768), binary=True)
        self.write("chars/Sff1/states.cns", "[Data]\r\n")
        overlay = ("; woo-overlay: cns compat (woo/tools/cns_fix.py)\r\n[Info]\r\nname = Sff1\r\nauthor = Rivaill\u00eb\r\n"
                   "localcoord = 640,480 ; woo-cache (was 320,240)\r\n[Files]\r\nsprite = ../../chars/Sff1/s.sff\r\n"
                   "cns = states.cns\r\npal1 = ../../chars/Sff1/s.act")
        self.write("chars_fix/Sff1/Sff1.def", overlay)
        self.write("chars_fix/Sff1/states.cns", "[Data]\r\n;woo: patched copy\r\n")
        result = self.tool("sff1_fix.py", "chars/Sff1/Sff1.def")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("fixed base", result.stdout)
        out = (self.root / "chars_fix/Sff1/Sff1.def").read_bytes()
        self.assertNotIn(b"\r\r\n", out)
        self.assertEqual(out.decode().split("\r\n"), overlay.replace("sprite = ../../chars/Sff1/s.sff", "sprite = s.sff")
                         .split("\r\n"))
        fixed = woolib.read_sff1((self.root / "chars_fix/Sff1/s.sff").read_bytes())
        self.assertTrue(fixed[1]["data"])  # 0,0 has its own pixels now

    def test_pal_scan_fix_writes_crlf_and_repairs_doubled_lines(self):
        self.write("woo/roster/summary.csv", "def,display,series,tier,persona,mode,ai,moves\n")
        damaged = (b"; woo-overlay: cache\r\r\n[Files]\r\r\nsprite = s.sff\r\r\nanim = Anima\xe7\xf5es.air\r\r\n"
                   b"pal1 = a.act\r\r\npal2 = b.act\r\r\npal3 = c.act")
        p = self.write("chars_fix/EGX-Daishinkan/EGX-Daishinkan.def", damaged, binary=True)
        for _ in range(2):  # a second run must not double anything either
            result = self.tool("pal_scan.py", "--fix")
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(p.read_bytes(), b"; woo-overlay: cache\r\n[Files]\r\nsprite = s.sff\r\nanim = Anima\xe7\xf5es.air\r\n"
                         b"pal1 = a.act\r\n"
                         b";woo: junk palette (placeholder colours on the body) ;pal2 = b.act\r\npal3 = c.act")

    def test_report_of_a_partial_run_keeps_the_other_rows(self):
        self.write("woo/roster/summary.csv", "def,display,series,tier,persona,mode,ai,moves\nchars/A/A.def,A,x,3,zoner,pilot,none,1\n")
        self.write("woo/roster/pal_scan.tsv", "def\tpal\tplaceholder_share\tverdict\nchars/Z/Z.def\tpal2\t0.500\tJUNK\n")
        result = self.tool("pal_scan.py", "--only", "chars/A/")
        self.assertIn("chars/Z/Z.def\tpal2", (self.root / "woo/roster/pal_scan.tsv").read_text(encoding="utf-8"),
                      result.stdout + result.stderr)

    def test_select_def_guard(self):
        sel, src = self.write("data/select.def", "[Characters]\r\nkfm\r\n"), self.write("woo/pack_src/select.def", "x")
        stamp, backups = self.root / "woo/roster/select_written.sha256", self.root / "woo/rollback"
        self.assertEqual(woolib.guarded_replace(sel, b"[Characters]\r\nkfm\r\n", src, backups, stamp), "unchanged")
        self.assertEqual(woolib.guarded_replace(sel, b"[Characters]\r\nkfm\r\nsuave\r\n", src, backups, stamp), "written")
        sel.write_bytes(b"[Characters]\r\nsuave\r\nkfm\r\n")  # select_order.py --write sorted it
        with self.assertRaisesRegex(RuntimeError, "--force"):
            woolib.guarded_replace(sel, b"[Characters]\r\nkfm\r\n", src, backups, stamp)
        self.assertEqual(sel.read_bytes(), b"[Characters]\r\nsuave\r\nkfm\r\n")
        self.assertEqual(woolib.guarded_replace(sel, b"[Characters]\r\nkfm\r\n", src, backups, stamp, force=True), "written")
        self.assertIn(b"[Characters]\r\nsuave\r\nkfm\r\n", [p.read_bytes() for p in backups.iterdir()])


class SelectOrder(Tree):
    """A3: missing measurement and rollback folder."""

    def test_prerequisites(self):
        self.write("data/select.def", "[Characters]\r\nchars/A/A.def\r\nrandomselect\r\nchars/B/B.def\r\n")
        self.write("woo/roster/summary.csv", "def,display,series,tier,persona,mode,ai,moves\r\n"
                   "chars/A/A.def,A,original,4,zoner,pilot,none,1\r\nchars/B/B.def,B,original,2,zoner,pilot,none,1\r\n")
        self.write("woo/series.txt", "[order]\noriginal\n")
        self.write("woo/lore.txt", "")
        result = self.tool("select_order.py")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("char_cache.tsv is missing: run python woo/tools/char_cache.py --measure", result.stderr)
        self.assertNotIn("Traceback", result.stderr)
        self.write("woo/roster/char_cache.tsv", "def\tfight_h\tgiant\nchars/A/A.def\t60\t\nchars/B/B.def\t60\t\n")
        result = self.tool("select_order.py", "--write")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(len(list((self.root / "woo/rollback").glob("select.def.*"))), 1)
        self.assertEqual((self.root / "data/select.def").read_bytes(),
                         b"[Characters]\r\nrandomselect\r\nchars/B/B.def\r\nchars/A/A.def\r\n")


STUB_RUN_MATCH = '''import sys
from pathlib import Path
from PIL import Image
root = Path(__file__).resolve().parents[2]
shots = root / "woo/test/health/shots"
shots.mkdir(parents=True, exist_ok=True)
Image.new("RGB", (100, 100)).save(shots / "shot.png")
with open(root / "woo/logs/health.log", "a", encoding="utf-8") as f:
    f.write("activity P1 act=5 moved=40 life=900\\nactivity P2 act=3 moved=20 life=800\\n")
print("Loading module")
'''


@unittest.skipIf(Image is None, "Pillow is not installed (pip install -r requirements.txt)")
class HealthRun(Tree):
    """B4: an odd-sized screenshot is closed before it is deleted; an odd one out gets the sparring partner."""

    def test_odd_screenshot_and_filler(self):
        self.write("woo/roster/summary.csv", "def,display,series,tier,persona,mode,ai,moves\r\n"
                   "chars/A/A.def,A,original,4,zoner,pilot,none,1\r\n")
        self.write("woo/tools/run_match.py", STUB_RUN_MATCH)
        (self.root / "woo/logs").mkdir()
        result = self.tool("health_run.py")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("Traceback", result.stderr)
        with open(self.root / "woo/roster/health_runtime.csv", encoding="utf-8", newline="") as f:
            rows = list(csv.DictReader(f))
        self.assertEqual([(r["def"], r["opponent"], r["portrait"]) for r in rows],
                         [("chars/A/A.def", "chars/Kiryu/Kiryu.def", "noshot")])
        self.assertEqual(list((self.root / "woo/test/health/shots").glob("*.png")), [])


def png8(indices, w, h):
    im = Image.frombytes("P", (w, h), bytes(indices))
    im.putpalette([v for k in range(256) for v in (k, 255 - k, 0)])
    buf = io.BytesIO()
    im.save(buf, "PNG")
    return buf.getvalue()


def sff2(sprites, palette):
    """sprites: [(grp, img, w, h, fmt, data)] -> SFF v2 bytes, one 1,1 palette, everything in the ldata block."""
    ldata = bytearray(palette)
    nodes = bytearray()
    for g, n, w, h, fmt, data in sprites:
        blob = struct.pack("<I", w * h) + data
        nodes += struct.pack("<HHHHhhHBBIIHH", g, n, w, h, 0, 0, 0, fmt, 8, len(ldata), len(blob), 0, 0)
        ldata += blob
    pal = struct.pack("<HHHHII", 1, 1, 256, 0, 0, len(palette))
    spo, pao = 512, 512 + len(nodes)
    ldo = pao + len(pal)
    head = bytearray(b"ElecbyteSpr\0" + bytes([0, 1, 0, 2])).ljust(36, b"\0")
    head += struct.pack("<IIIIIIII", spo, len(sprites), pao, 1, ldo, len(ldata), ldo + len(ldata), 0)
    return bytes(head.ljust(512, b"\0") + nodes + pal + ldata)


@unittest.skipIf(Image is None, "Pillow is not installed (pip install -r requirements.txt)")
class Imaging(unittest.TestCase):
    """B4: the PNG8, RLE8 and PCX paths decode the same without a deprecated Pillow call (gate.py runs this
    class with -W error::DeprecationWarning; here the warning is made an error in-process too)."""

    def test_decoders(self):
        import char_cache
        import font_rgba
        import sff_read
        palette = bytes(v for k in range(256) for v in (k, k, k, 255))
        b = sff2([(0, 0, 2, 2, 10, png8([1, 2, 3, 0], 2, 2)), (0, 1, 3, 1, 2, bytes([0x42, 5, 7]))], palette)
        with warnings.catch_warnings():
            warnings.simplefilter("error", DeprecationWarning)
            base, used = sff_read.v2_body(b)
            sprs, _, _ = char_cache.read_v2(b, {(0, 0), (0, 1)})
            rgba = font_rgba.pcx_rgba(pcx([1, 2, 3, 4], 2, 2, bytes(range(256)) * 3), bytes(range(256)) * 3)
        self.assertEqual(used, {1: 1, 2: 1, 3: 1, 5: 2, 7: 1})
        self.assertEqual(base[3], (3, 3, 3))
        self.assertEqual(sprs[(0, 0)].pimg.tobytes(), bytes([1, 2, 3, 0]))
        self.assertEqual(sprs[(0, 1)].pimg.tobytes(), bytes([5, 5, 7]))
        self.assertEqual(rgba.getpixel((1, 1)), (12, 13, 14, 255))  # index 4 -> palette bytes 12..14
        self.assertEqual(char_cache.rle8(bytes([0x42, 5, 7]), 5), bytes([5, 5, 7, 0, 0]))


if __name__ == "__main__":
    unittest.main()
