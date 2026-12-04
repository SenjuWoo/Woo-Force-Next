"""Small helpers shared by the woo tools: select.def entries, def [Files] sections, line handling for
overlay defs, the batch-suite index and SFF v1 / PCX / RLE8 decoding.

Standard library only, and no project root of its own: every function takes the root or the path it
works on, so a tool copied into a temporary tree (tests) never reads the real install through here.
"""
import csv
import os
import struct
from pathlib import Path

OVERLAY_MARK = "; woo-overlay"  # first line of every chars_fix overlay def a woo tool wrote
SPECIAL_ENTRIES = ("randomselect", "skipslot", "dummyslot", "empty")


# ---------------------------------------------------------------- text and lines
def ik_decode(b: bytes) -> str:
    """How Ikemen reads a def: UTF-8, else Shift-JIS (common.go decodeShiftJIS)."""
    try:
        return b.decode("utf-8")
    except UnicodeDecodeError:
        return b.decode("shift_jis", errors="replace")


def split_lines(text: str):
    """Lines of a def. Older woo tools wrote CR CR LF (a text-mode write of CRLF); folding it here keeps
    a read-modify-write cycle from doubling the blank lines. A final newline gives a final ''."""
    t = text.replace("\r\r\n", "\n").replace("\r\n", "\n")
    return t.replace("\r", "\n").split("\n")


def lines_of(b: bytes):
    return split_lines(ik_decode(b))


def read_lines(path: Path):
    """-> (lines, codec) of an overlay def for an in-place edit; write_lines(path, lines, codec) gives back
    every untouched line byte for byte. UTF-8 when the file is valid UTF-8 (every overlay the tools write),
    else latin-1, where any byte round-trips (a lossy decode would rewrite the def's own file names)."""
    b = Path(path).read_bytes()
    try:
        return split_lines(b.decode("utf-8")), "utf-8"
    except UnicodeDecodeError:
        return split_lines(b.decode("latin-1")), "latin-1"


def write_lines(path: Path, lines, encoding="utf-8"):
    """Write CRLF lines byte-exactly (no text-mode newline translation, so never CR CR LF)."""
    Path(path).write_bytes("\r\n".join(lines).encode(encoding))


def atomic_write_bytes(path: Path, data: bytes):
    """Replace `path` with `data` via a temporary file in the same folder."""
    path = Path(path)
    tmp = path.with_name(path.name + ".woo_tmp")
    tmp.write_bytes(data)
    os.replace(tmp, path)


# ---------------------------------------------------------------- data/select.def
def select_defs(select_def: Path):
    """Character defs exactly as data/select.def lists them (overlays included), first listing wins."""
    out, section = [], ""
    for ln in Path(select_def).read_text(encoding="utf-8").splitlines():
        s = ln.split(";", 1)[0].strip()
        if s.startswith("["):
            section = s.lower()
            continue
        if section != "[characters]" or not s:
            continue
        e = s.split(",")[0].strip().replace("\\", "/")
        if e.lower() in SPECIAL_ENTRIES:
            continue
        if not e.lower().endswith(".def"):
            e = f"{e}/{Path(e).name}.def"
        if not e.lower().startswith(("chars/", "chars_fix/")):
            e = "chars/" + e
        out.append(e)
    return list(dict.fromkeys(out))


def original_def(routed: str) -> str:
    """chars_fix/<x>/y.def -> chars/<x>/y.def (other paths unchanged)."""
    return "chars/" + routed.split("/", 1)[1] if routed.lower().startswith("chars_fix/") else routed


# ---------------------------------------------------------------- character defs
def def_files(path_or_bytes, encoding="latin-1", errors="strict"):
    """{key_lower: value} from every [Files] section of a def (first value of a key wins). Lines are split
    on bytes (CR/LF only), so a stray 0x85 in a Latin-1 comment is not taken for a line break."""
    raw = path_or_bytes if isinstance(path_or_bytes, (bytes, bytearray)) else Path(path_or_bytes).read_bytes()
    out, on = {}, False
    for ln in bytes(raw).splitlines():
        s = ln.split(b";", 1)[0].strip()
        if s.startswith(b"["):
            on = s.lower().startswith(b"[files]")
            continue
        if on and b"=" in s:
            k, v = s.split(b"=", 1)
            out.setdefault(k.strip().lower().decode("latin-1"), v.strip().strip(b'"').decode(encoding, errors))
    return out


def ini(text: str, section: str):
    """{key_lower: value} of one ini section (first value wins)."""
    out, on = {}, False
    for ln in text.splitlines():
        s = ln.split(";", 1)[0].strip()
        if s.startswith("["):
            on = s.lower() == f"[{section}]"
            continue
        if on and "=" in s:
            k, v = s.split("=", 1)
            out.setdefault(k.strip().lower(), v.strip().strip('"'))
    return out


def stand_sprite(air: Path):
    """First frame sprite of action 0 (the stand animation); falls back to 0,0."""
    import re
    if air.is_file():
        on = False
        for ln in air.read_bytes().decode("latin-1").splitlines():
            t = ln.split(";", 1)[0].strip()
            if t.lower().startswith("[begin action"):
                on = re.sub(r"\s+", " ", t.lower()).rstrip("]").split(" ")[-1] == "0"
                continue
            if on and re.match(r"^-?\d+\s*,\s*-?\d+\s*,", t):
                g, n = (int(x) for x in t.split(",")[:2])
                return (g, n) if g >= 0 and n >= 0 else (0, 0)
    return (0, 0)


def overlay_lines(def_path: Path, def_rel: str, mark: str, values=None, keys=None, comment=";woo: "):
    """Lines of a chars_fix overlay for `def_rel` (chars/<...>/<x>.def): the original def with every
    [Files] path that exists in the character's folder rewritten to point back at it.
    values: {key_lower: replacement} - a str is written as is (a file next to the overlay), None
    comments the line out behind `comment`. keys: rewrite only these keys' paths (default: all)."""
    values = values or {}
    rel_dir = Path(def_rel).parent  # chars/<...>
    up = "../" * len(rel_dir.parts)  # back to the root from chars_fix/<...>
    lines, in_files = ([mark] if mark else []), False
    for ln in Path(def_path).read_bytes().decode("latin-1").splitlines():
        s = ln.strip()
        if s.startswith("["):
            in_files = s.lower().startswith("[files]")
        elif in_files and "=" in s and not s.startswith(";"):
            k, v = s.split("=", 1)
            key = k.strip().lower()
            v = v.split(";", 1)[0].strip().strip('"')
            if key in values:
                ln = f"{k.strip()} = {values[key]}" if values[key] is not None else f"{comment}{ln}"
            elif (keys is None or key in keys) and v and (Path(def_path).parent / v).exists():
                ln = f"{k.strip()} = {up}{rel_dir.as_posix()}/{v}"
            # else not in the char folder (e.g. stcommon = common1.cns): keep it, Ikemen finds it in data/
        lines.append(ln)
    return lines


def set_files_values(lines, values, comment=";woo: "):
    """Edit an existing overlay's [Files] lines in place: {key_lower: value or None}; None comments the
    line out behind `comment`. Keys the overlay lacks are added at the end of its first [Files] section.
    Every other line (marks, [Info] localcoord, cns copies, ...) is kept."""
    out, in_files, done, files_end = [], False, set(), None
    for ln in lines:
        s = ln.strip()
        if s.startswith("["):
            if in_files and files_end is None:
                files_end = len(out)
            in_files = s.lower().startswith("[files]")
        elif in_files and "=" in s and not s.startswith(";"):
            key = s.split("=", 1)[0].strip().lower()
            if key in values:
                done.add(key)
                v = values[key]
                ln = f"{s.split('=', 1)[0].strip()} = {v}" if v is not None else f"{comment}{ln}"
        out.append(ln)
    if in_files and files_end is None:
        files_end = len(out)
        while files_end > 0 and not out[files_end - 1].strip():
            files_end -= 1
    add = [f"{k} = {v}" for k, v in values.items() if k not in done and v is not None]
    if add:
        if files_end is None:
            out += ["[Files]"] + add
        else:
            out[files_end:files_end] = add
    return out


def guarded_replace(target: Path, data: bytes, source: Path, backup_dir: Path, stamp: Path, force=False):
    """Replace a generated file without wiping edits made after it was generated.

    `stamp` holds the SHA-256 of what this generator last wrote. When the current file differs from that
    (or, with no stamp yet, is newer than `source`), something else changed it - e.g. select_order.py
    --write sorted data/select.def - and the write is refused unless force=True. Every replacement first
    copies the current file to backup_dir/<name>.<time>. Returns "unchanged" or "written"."""
    import hashlib
    import shutil
    import time
    target, stamp = Path(target), Path(stamp)
    cur = target.read_bytes() if target.is_file() else None
    if cur == data:
        stamp.parent.mkdir(parents=True, exist_ok=True)
        stamp.write_text(hashlib.sha256(data).hexdigest() + "\n", encoding="ascii")
        return "unchanged"
    if cur is not None and not force:
        rec = stamp.read_text(encoding="ascii").strip() if stamp.is_file() else ""
        ours = (rec == hashlib.sha256(cur).hexdigest()) if rec else \
            target.stat().st_mtime <= Path(source).stat().st_mtime
        if not ours:
            raise RuntimeError(f"{target.name} was changed after it was last generated (for example by "
                               f"select_order.py --write); rerun with --force to replace it (the current file "
                               f"is backed up to {Path(backup_dir).name}/ first)")
    if cur is not None:
        Path(backup_dir).mkdir(parents=True, exist_ok=True)
        base = Path(backup_dir) / f"{target.name}.{time.strftime('%Y-%m-%d_%H%M%S')}"
        bak, n = base, 1
        while bak.exists():
            bak, n = base.with_name(f"{base.name}.{n}"), n + 1
        shutil.copy2(target, bak)
    atomic_write_bytes(target, data)
    stamp.parent.mkdir(parents=True, exist_ok=True)
    stamp.write_text(hashlib.sha256(data).hexdigest() + "\n", encoding="ascii")
    return "written"


def is_overlay(path: Path) -> bool:
    return Path(path).is_file() and Path(path).read_bytes()[:len(OVERLAY_MARK)] == OVERLAY_MARK.encode()


def merge_report(path: Path, header: str, rows, replaced):
    """Tab-separated report: keep the existing rows whose first column is not in `replaced` (a partial run,
    e.g. --only, must not truncate the full-roster report), then append `rows` (lines without newline).
    replaced=None writes a fresh report."""
    path = Path(path)
    keep = []
    if path.is_file() and replaced is not None:
        old = path.read_text(encoding="utf-8").splitlines()
        if old and old[0] == header:
            keep = [ln for ln in old[1:] if ln and ln.split("\t", 1)[0] not in replaced]
    path.write_bytes(("\n".join([header, *keep, *rows]) + "\n").encode("utf-8"))


# ---------------------------------------------------------------- woo/roster/summary.csv
def load_summary(root: Path):
    """Rows of woo/roster/summary.csv as dicts. The file is closed before returning; legacy FAILED rows
    (older analyzers wrote them into the index) and short rows are dropped."""
    with open(Path(root) / "woo" / "roster" / "summary.csv", encoding="utf-8", newline="") as f:
        reader = csv.DictReader(f)
        names = reader.fieldnames or []
        return [r for r in reader
                if r.get("display") != "FAILED" and None not in r and all(r.get(k) is not None for k in names)]


# ---------------------------------------------------------------- palettes
def act_colors(raw: bytes):
    """An .act as Ikemen draws it (image.go readActPalette reverses it: destIdx := 255 - i)."""
    raw = raw[:768].ljust(768, b"\0")
    return [tuple(raw[3 * (255 - k):3 * (255 - k) + 3]) for k in range(256)]


def is_neon(c):
    """A flood of these is a debug palette (Gogeta_Blue pal3-5: whole body one neon green)."""
    return max(c) >= 200 and min(c) <= 60 and max(c) - min(c) >= 190


# ---------------------------------------------------------------- SFF v1, PCX, RLE8
def read_sff1(b: bytes):
    """SFF v1 subfiles in file order: dicts with ax, ay, grp, img, link, same, comment, data."""
    nimg, first = struct.unpack("<II", b[20:28])
    subs, off = [], first
    for _ in range(nimg):
        if not off or off + 32 > len(b):
            break
        nxt, ln, ax, ay, grp, img, link, same = struct.unpack("<IIhhHHHB", b[off:off + 19])
        subs.append({"ax": ax, "ay": ay, "grp": grp, "img": img, "link": link, "same": same,
                     "comment": b[off + 19:off + 32], "data": b[off + 32:off + 32 + ln]})
        off = nxt
    return subs


def pcx_decode(d: bytes):
    """8-bit PCX -> (indices padded to the bytes-per-line width, bytes per line, height)."""
    xmin, ymin, xmax, ymax = struct.unpack("<HHHH", d[4:12])
    bpl = struct.unpack("<H", d[66:68])[0]
    h = ymax - ymin + 1
    end = len(d) - 769 if len(d) > 769 and d[-769] == 0x0C else len(d)
    px, i = bytearray(), 128
    while len(px) < bpl * h and i < end:
        c = d[i]
        i += 1
        if c >= 0xC0:
            px += bytes([d[i]]) * (c & 0x3F)
            i += 1
        else:
            px.append(c)
    return px[:bpl * h], bpl, h


def rle8(d: bytes) -> bytearray:
    """SFF v2 RLE8 body (after its 4-byte length) -> palette indices."""
    px, i = bytearray(), 0
    while i < len(d):
        c = d[i]
        i += 1
        if c & 0xC0 == 0x40 and i < len(d):
            px += bytes([d[i]]) * (c & 0x3F)
            i += 1
        else:
            px.append(c)
    return px
