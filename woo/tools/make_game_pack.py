"""Build the playable-game download: the install folder with only the characters listed in docs/ROSTER.tsv, as ZIP parts.

GitHub Releases take files up to 2 GiB, so the game is a set of independent ZIP parts (part01 holds the engine, motif, brain,
stages and sound; the rest hold characters). Extract every part into the same empty folder, in any order; no joining needed.

What goes in:
  * Ikemen GO, the motif, fonts, libraries, the brain (external/mods, data/woo_brain.zss), woo/ knowledge files and the two analyzer scripts
  * stages/ and sound/
  * for every character in the roster file: its chars/<folder> (and chars_fix/<folder> overlay when the roster entry uses one),
    plus any other folder its files point into (reported)
  * woo/roster/chars/<profile>.json for those characters, and gate_learned.tsv reduced to them (empty when there is none)
  * a release data/select.def (listed characters only; the freed cells at the end of the grid become blank), a release
    save/config.ini, a first-read README.txt
The release config is Ikemen GO's own default config (read from the Ikemen_GO.exe being packed, or --stock-config FILE)
with only the pack's settings in RELEASE_SETTINGS applied, so nothing from the builder's own save/config.ini (key binds,
frame rate, rumble, ...) is published.
What stays out: every other character, logs, tests, rollbacks, saves, the engine's moved-aside samples, generated overlays of other characters.

A part is closed before a file would take it past --part-mb, so no part reaches GitHub's 2 GiB limit; --out must be empty.

usage: python make_game_pack.py --version 0.9.0-beta.1 --out <folder> [--roster docs/ROSTER.tsv] [--part-mb 1900] [--dry-run]
                                [--stock-config FILE]
"""
import argparse
import csv
import hashlib
import json
import os
import re
import sys
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import roster_analyzer  # noqa: E402  (slug)
from woolib import def_files  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
ROOT_FILES = ["Ikemen_GO.exe", "LICENSES.txt", "README.Ikemen-GO.md"]
ROOT_DIRS = ["data", "external", "font", "lib", "video", "stages", "sound"]
SKIP_DIRS = {"data/_ikemen_orig"}  # the engine files this project replaced, kept only for rollback
WOO_FILES = ["profiles.ini", "lore.txt", "lore_extra.txt", "duos.txt", "series.txt", "tools/roster_analyzer.py", "tools/identity.py"]
GITHUB_LIMIT = 2 * 1024**3  # bytes per release asset

# Ikemen GO v1.0.0 embeds its default config.ini; this is how that text starts inside the executable.
STOCK_MARK = b"; -=====================================================-\n; Configuration file for Ikemen GO"
# (section, key, value) the release changes from Ikemen's defaults; a callable gets the default value.
RELEASE_SETTINGS = [
    ("Common", "States", lambda v: v if "data/woo_brain.zss" in v else v.rstrip() + ", data/woo_brain.zss"),
    ("Options", "Difficulty", "8"),
    ("Options", "Time", "-1"),                    # Watch mode rounds without a timer (the stall breaker ends them)
    ("Options", "Team.SingleVsTeamLife", "150"),
    ("Options", "Simul.LoseOnKO", "0"),
    ("Config", "Motif", "data/mugen1/system.def"),
    ("Config", "BootLoadingMode", "2"),
    ("Config", "FirstRun", "0"),
    ("Config", "WindowTitle", "Woo Force Next"),
    ("Video", "GameWidth", "1920"),
    ("Video", "GameHeight", "1080"),
    ("Video", "Fullscreen", "1"),
    ("Video", "MSAA", "4"),                      # so it starts on any GPU
    # the pack's key layout, as the English splash shows it (woo/tools/logo_en.py)
    *[("Keys_P1", k, v) for k, v in (("up", "w"), ("down", "s"), ("left", "a"), ("right", "d"), ("a", "p"),
                                     ("b", "LBRACKET"), ("c", "RBRACKET"), ("x", "SEMICOLON"), ("y", "QUOTE"),
                                     ("z", "BACKSLASH"), ("start", "MINUS"), ("d", "q"), ("w", "e"))],
    *[("Keys_P2", k, v) for k, v in (("up", "UP"), ("down", "DOWN"), ("left", "LEFT"), ("right", "RIGHT"), ("a", "u"),
                                     ("b", "i"), ("c", "o"), ("x", "j"), ("y", "k"), ("z", "l"), ("start", "RETURN"),
                                     ("d", "y"), ("w", "h"))],
]


def norm(p: str) -> str:
    return p.replace("\\", "/").lower()


# ------------------------------------------------------------------ which folders
_listing = {}


def real_case(root: Path, rel: str):
    """On-disk casing of `rel` (the disk ignores case, the ZIP does not), or None if it does not exist. Walks the
    folder names instead of resolve(), so a junctioned chars/ (setup_ikemen --mugen layout) stays inside root."""
    cur, out = root, []
    for part in rel.split("/"):
        if cur not in _listing:
            try:
                _listing[cur] = {e.name.lower(): e.name for e in os.scandir(cur)}
            except OSError:
                _listing[cur] = {}
        name = _listing[cur].get(part.lower())
        if name is None:
            return None
        out.append(name)
        cur = cur / name
    return "/".join(out)


def canonical(root: Path, fs):
    """One entry per existing folder, in its real casing."""
    out = {}
    for f in fs:
        c = real_case(root, f)
        if c:
            out[c.lower()] = c
    return set(out.values())


def plan_folders(root: Path, roster):
    folders = set()  # relative dirs: chars/<x>, chars_fix/<x>
    for r in roster:
        d = r["def"].replace("\\", "/")
        top, rest = d.split("/", 1)
        folder = "/".join(rest.split("/")[:-1])
        folders.add(f"chars/{folder}")
        if top == "chars_fix":
            folders.add(f"chars_fix/{folder}")
    folders = canonical(root, folders)
    extra = {}
    for r in roster:  # files the def points at that live in another character's folder
        dp = root / r["def"]
        for k, v in def_files(dp).items():
            if not v or not (k in ("sprite", "anim", "cmd", "cns", "stcommon", "sound") or re.fullmatch(r"st\d*|pal\d+", k)):
                continue
            t = Path(os.path.normpath(dp.parent / v))  # no resolve(): junctions keep their in-root path
            try:
                rel = t.relative_to(root).as_posix()
            except ValueError:
                continue
            if not t.exists() or rel.startswith(("data/", "stages/", "sound/")) or "/" not in rel:
                continue
            top = "/".join(rel.split("/")[:-1])
            if rel.split("/")[0] in ("chars", "chars_fix") and not any(rel.lower().startswith(f.lower() + "/") for f in folders):
                extra.setdefault(top, set()).add(r["def"])
    return canonical(root, folders | set(extra)), extra


def files_in(root: Path, rel: str):
    base = root / rel
    for p in sorted(base.rglob("*")):
        if p.is_file():
            yield p


# ------------------------------------------------------------------ release select.def
def release_select(root: Path, included) -> bytes:
    raw = (root / "data" / "select.def").read_bytes().decode("utf-8")
    nl = "\r\n" if "\r\n" in raw else "\n"
    lines = raw.splitlines()
    start = next(i for i, ln in enumerate(lines) if ln.strip().lower() == "[characters]") + 1
    end = next((i for i in range(start, len(lines)) if lines[i].strip().startswith("[")), len(lines))
    while end > start and (not lines[end - 1].strip() or lines[end - 1].lstrip().startswith(";")):
        end -= 1
    body = lines[start:end]

    def kind(ln):
        k = ln.split(";", 1)[0].split(",", 1)[0].strip().lower()
        return "skip" if k == "skipslot" else "random" if k == "randomselect" else "char" if k else "other"

    keep = [ln for ln in body if kind(ln) == "char" and norm(ln.split(",", 1)[0].strip()) in included]
    randoms = sum(1 for ln in body if kind(ln) == "random")
    fill = ["randomselect"] * randoms + keep
    cells = sum(1 for ln in body if kind(ln) in ("char", "random"))
    if len(fill) > cells:
        raise ValueError(f"select.def: {len(fill)} entries for {cells} cells")
    fill += ["skipslot"] * (cells - len(fill))  # the freed cells sit at the end of the grid: blank rows, not holes
    it = iter(fill)
    new_body = [next(it) if kind(ln) in ("char", "random") else ln for ln in body]
    print(f"select.def: {len(keep)} characters, {randoms} random slots, {cells - randoms - len(keep)} blank cells at the end")
    missing = included - {norm(ln.split(',', 1)[0].strip()) for ln in keep}
    if missing:
        print("   NOT in select.def (roster entries without a cell):", len(missing), sorted(missing)[:5])
    return (nl.join(lines[:start] + new_body + lines[end:]) + nl).encode("utf-8")


# ------------------------------------------------------------------ release save/config.ini
def stock_config(exe: bytes) -> str:
    """Ikemen GO's default config.ini as embedded in its executable."""
    i = exe.find(STOCK_MARK)
    if i < 0:
        raise ValueError("Ikemen GO's default config was not found in the executable; pass --stock-config FILE")
    end = exe.find(b"\0", i)
    text = exe[i:end if end > 0 else len(exe)].decode("ascii")
    for need in ("[Common]", "[Options]", "[Config]", "[Video]", "[Keys_P1]", "[Keys_P2]"):
        if need not in text:
            raise ValueError(f"the default config read from the executable has no {need} section")
    return text


def release_config(stock: str) -> bytes:
    """Ikemen's defaults plus RELEASE_SETTINGS; every setting must hit exactly one line of its section."""
    lines = stock.replace("\r\n", "\n").split("\n")
    for section, key, value in RELEASE_SETTINGS:
        head = next((i for i, ln in enumerate(lines) if ln.strip().lower() == f"[{section.lower()}]"), None)
        if head is None:
            raise ValueError(f"default config has no [{section}] section")
        end = next((i for i in range(head + 1, len(lines)) if lines[i].lstrip().startswith("[")), len(lines))
        rx = re.compile(rf"^(\s*{re.escape(key)}\s*=\s*)(.*?)\s*$", re.I)
        hits = [i for i in range(head + 1, end) if rx.match(lines[i])]
        if len(hits) != 1:
            raise ValueError(f"[{section}] {key}: {len(hits)} lines in the default config, expected 1")
        m = rx.match(lines[hits[0]])
        lines[hits[0]] = m.group(1) + (value(m.group(2)) if callable(value) else value)
    return "\r\n".join(lines).encode("utf-8")


def release_gate(root: Path, included) -> bytes:
    p = root / "woo" / "roster" / "gate_learned.tsv"
    if not p.is_file():  # a fresh roster has learned nothing yet: ship an empty baseline
        print("gate_learned.tsv: none yet, shipping an empty one")
        return b""
    out = [ln for ln in p.read_text(encoding="utf-8").splitlines() if norm(ln.split("\t", 1)[0]) in included]
    return ("\n".join(out) + "\n").encode("utf-8") if out else b""


def readme_txt(version: str) -> bytes:
    return f"""WOO FORCE NEXT {version}  (BETA)
================================

This is BETA software: unfinished, with known bugs, tested on one machine only. Behaviour and balance change between betas.
Known problems: https://github.com/SenjuWoo/Woo-Force-Next/blob/main/docs/KNOWN-ISSUES.md

HOW TO INSTALL
1. Make an empty folder anywhere (not inside Program Files), for example C:\\Games\\Woo Force Next.
2. Extract EVERY part of the download (Woo-Force-Next-Game-{version}-part01.zip, part02, ...) into that same folder, in any order.
   Windows Explorer can do it, so can 7-Zip. Let it merge folders.
3. Check the files against SHA256SUMS.txt if you like.
4. Start Ikemen_GO.exe. For AI-vs-AI pick Watch mode. The brain writes woo\\logs\\brain.log.

The game opens full screen at 1920x1080. Edit save\\config.ini for window, resolution and controls (MSAA is set to 4 so it starts on any GPU).
Characters, stages, sounds and the screenpack belong to their authors; the character list with authors is in ROSTER.tsv.
Ikemen GO is MIT licensed (LICENSES.txt). The brain and tools are MIT licensed (https://github.com/SenjuWoo/Woo-Force-Next).
If you are a rights holder and want something removed, open an issue at that address and it will be removed.
""".replace("\n", "\r\n").encode("utf-8")


# ------------------------------------------------------------------ write the parts
def write_parts(plan, out: Path, version: str, limit: int):
    """ZIP parts that each stay under `limit` bytes: a part is closed before the next file could take it past."""
    parts, z = [], None
    cd = 22  # central directory bytes of the open part (end record included), grows per entry

    def open_part():
        nonlocal z, cd
        if z:
            z.close()
        path = out / f"Woo-Force-Next-Game-{version}-part{len(parts) + 1:02d}.zip"
        parts.append(path)
        z = zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED, compresslevel=6, allowZip64=True)
        cd = 22

    open_part()
    for done, (arc, src) in enumerate(plan):
        size = len(src) if isinstance(src, bytes) else src.stat().st_size
        name = len(arc.encode("utf-8"))
        # deflate's worst case is about 0.1% over the input; local header + zip64 extra + data descriptor
        need = size + size // 1000 + 1024 + name
        entry = 46 + 28 + name
        if need + entry + 22 > GITHUB_LIMIT:
            raise ValueError(f"{arc} ({size} bytes) cannot fit in one {GITHUB_LIMIT}-byte part")
        if z.infolist() and z.fp.tell() + need + cd + entry > limit:
            print(f"  part {len(parts)} closed at {z.fp.tell() / 2**30:.2f} GiB; {done}/{len(plan)} files", flush=True)
            open_part()
        if isinstance(src, bytes):
            zi = zipfile.ZipInfo(arc, date_time=(2026, 10, 22, 0, 0, 0))
            zi.compress_type = zipfile.ZIP_DEFLATED
            zi.external_attr = 0o644 << 16
            z.writestr(zi, src)
        else:
            z.write(src, arc)
        cd += entry
    z.close()
    for p in parts:
        if p.stat().st_size >= GITHUB_LIMIT:
            raise ValueError(f"{p.name} is {p.stat().st_size} bytes, over GitHub's {GITHUB_LIMIT}")
    return parts


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--version", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--roster", default=str(ROOT / "docs" / "ROSTER.tsv"))
    ap.add_argument("--part-mb", type=int, default=1900, help="largest ZIP part in MB (GitHub's limit is 2048 MiB)")
    ap.add_argument("--dry-run", action="store_true", help="report only: counts, sizes, dependencies; write nothing")
    ap.add_argument("--stock-config", default="", help="Ikemen GO default config.ini to start from (default: read from Ikemen_GO.exe)")
    a = ap.parse_args()
    out = Path(a.out)
    limit = a.part_mb * 1000 * 1000
    if limit > GITHUB_LIMIT - 64 * 1024**2:
        ap.error(f"--part-mb {a.part_mb} leaves no margin under GitHub's {GITHUB_LIMIT} bytes")
    if not a.dry_run and out.exists() and any(out.iterdir()):
        ap.error(f"--out {out} is not empty: old parts would sit next to the new SHA256SUMS.txt")

    with open(a.roster, encoding="utf-8", newline="") as fh:
        roster = list(csv.DictReader(fh, delimiter="\t"))
    included = {norm(r["def"]) for r in roster}
    print(f"roster file: {len(roster)} characters")
    folders, extra = plan_folders(ROOT, roster)
    print(f"folders: {len(folders)} ({len(extra)} pulled in because an included character points into them)")
    for top, who in list(extra.items())[:8]:
        print("   extra:", top, "<-", sorted(who)[:2])

    stock = (Path(a.stock_config).read_text(encoding="utf-8") if a.stock_config
             else stock_config((ROOT / "Ikemen_GO.exe").read_bytes()))
    plan = []  # (arcname, Path or bytes)
    for f in ROOT_FILES:
        if (ROOT / f).exists():
            plan.append((f, ROOT / f))
    for d in ROOT_DIRS:
        for p in files_in(ROOT, d):
            rel = p.relative_to(ROOT).as_posix()
            if any(rel.startswith(s + "/") for s in SKIP_DIRS) or rel in ("data/select.def", "data/woo_brain.zss.bak") or rel.endswith(".bak"):
                continue
            plan.append((rel, p))
    plan.append(("data/select.def", release_select(ROOT, included)))
    plan.append(("save/config.ini", release_config(stock)))
    for f in WOO_FILES:
        plan.append((f"woo/{f}", ROOT / "woo" / f))
    plan.append(("woo/roster/gate_learned.tsv", release_gate(ROOT, included)))
    plan.append(("woo/logs/.keep", b""))
    n_prof = 0
    for r in roster:
        pj = ROOT / "woo" / "roster" / "chars" / f"{roster_analyzer.slug(r['def'])}.json"
        if pj.exists():
            plan.append((f"woo/roster/chars/{pj.name}", pj))
            n_prof += 1
    print(f"profiles: {n_prof}/{len(roster)}")
    plan.append(("ROSTER.tsv", Path(a.roster)))
    plan.append(("README.txt", readme_txt(a.version)))
    head_n = len(plan)
    seen = {arc.lower() for arc, _ in plan}
    for fol in sorted(folders):
        for p in files_in(ROOT, fol):
            arc = p.relative_to(ROOT).as_posix()
            if arc.lower() not in seen:
                seen.add(arc.lower())
                plan.append((arc, p))
    total = sum((len(x) if isinstance(x, bytes) else x.stat().st_size) for _, x in plan)
    print(f"files: {len(plan)} (engine/data/stages/sound/woo: {head_n}); uncompressed {total / 2**30:.1f} GiB")
    if a.dry_run:
        return 0

    out.mkdir(parents=True, exist_ok=True)
    parts = write_parts(plan, out, a.version, limit)
    sums = []
    for p in parts:
        h = hashlib.sha256()
        with open(p, "rb") as f:
            for chunk in iter(lambda: f.read(1 << 22), b""):
                h.update(chunk)
        sums.append(f"{h.hexdigest()}  {p.name}")
    (out / "SHA256SUMS.txt").write_text("\n".join(sums) + "\n", encoding="utf-8", newline="\n")
    with open(out / "manifest.json", "w", encoding="utf-8") as fh:
        json.dump({"version": a.version, "parts": [p.name for p in parts], "files": len(plan)}, fh)
    print(f"wrote {len(parts)} parts, {sum(p.stat().st_size for p in parts) / 2**30:.1f} GiB, SHA256SUMS.txt")
    return 0


if __name__ == "__main__":
    sys.exit(main())
