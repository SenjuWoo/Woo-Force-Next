"""Install check: every character data/select.def lists must have the files its def names.

One missing sprite, animation, command or state file makes Ikemen GO panic while it loads the select list,
so the game never reaches the menu (seen 2026-12: a cleanup that deleted "*.part" files as unfinished
downloads broke four characters whose authors named their real state files CAP.part, HUB.part, SYS.part).
Static, no engine, a few seconds for 1,000 characters. Palettes are not checked: a missing palette only
costs a colour.

usage: python install_check.py [--root DIR] [--json]
Exits 1 when a file is missing (each one is listed with its character), 2 when there is no select.def.
"""
import argparse
import json
import re
import sys
from pathlib import Path

from woolib import def_files, select_defs

NEEDED = re.compile(r"^(sprite|anim|sound|cmd|cns|stcommon|st\d*)$")
STATE = re.compile(r"^(cns|stcommon|st\d*)$")


def motif_dir(root: Path) -> str:
    cfg = root / "save" / "config.ini"
    m = re.search(r"(?m)^Motif\s*=\s*(\S+)", cfg.read_text(encoding="utf-8", errors="replace")) if cfg.exists() else None
    return str(Path(m.group(1)).parent).replace("\\", "/") if m else "data"


def missing_files(root: Path):
    """[(def as listed, key, value)] for every needed [Files] value that resolves to no file. The engine
    looks next to the def, then in the game folder, the motif folder and data/; a state file may also be
    its ZSS twin (data/common1.cns.zss answers stcommon = common1.cns)."""
    root = Path(root)
    bases = ("", motif_dir(root), "data")
    out = []
    for rel in select_defs(root / "data" / "select.def"):
        d = root / rel
        if not d.is_file():
            out.append((rel, "def", rel))
            continue
        for key, val in def_files(d).items():
            if not val or not NEEDED.match(key):
                continue
            val = val.replace("\\", "/")
            names = {val}
            try:  # a def is UTF-8 or a legacy code page: a name with an accent is right in one of the two
                names.add(val.encode("latin-1").decode("utf-8"))
            except UnicodeError:
                pass
            cands = [base / n for n in names for base in [d.parent] + [root / b for b in bases]]
            if STATE.match(key):
                cands += [c.with_name(c.name + ".zss") for c in cands]
            if not any(c.is_file() for c in cands):
                out.append((rel, key, val))
    return out


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=str(Path(__file__).resolve().parents[2]))
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args()
    root = Path(a.root)
    if not (root / "data" / "select.def").is_file():
        print(f"no data/select.def under {root}", file=sys.stderr)
        raise SystemExit(2)
    listed = select_defs(root / "data" / "select.def")
    bad = missing_files(root)
    if a.json:
        print(json.dumps({"characters": len(listed), "missing": [{"def": r, "key": k, "file": v} for r, k, v in bad]}))
    else:
        for rel, key, val in bad:
            print(f"MISSING {rel}: {key} = {val}")
        print(f"{len(listed)} characters, {len(bad)} missing file(s) in {len({r for r, _, _ in bad})} character(s)")
    raise SystemExit(1 if bad else 0)
