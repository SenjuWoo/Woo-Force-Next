"""The source gate: every check that needs no game, one verdict line each, then GATE: PASS or GATE: FAIL.

usage: python woo/tools/gate.py [--quick]

  compileall   python -m compileall -q woo/tools tests
  ruff         ruff check --select E9,F63,F7,F82 woo/tools tests        (requirements-ci.txt)
  unittest     python -m unittest discover -s tests                     (skipped by --quick)
  imaging      Pillow and NumPy import, and the PNG8/RLE8/PCX decoders run, with DeprecationWarning as an error
  selftest     roster_analyzer.py --selftest and the identity.py self-check
  install      install_check.py: every listed character has its files (only where data/select.def exists)
  lua syntax   every .lua Git knows about (tracked or new, not ignored): luac5.1/luac -p, else loadfile() in a runner
  lua tests    every tests/test_*.lua, found by glob                    (skipped by --quick)

Lua tools are looked up on PATH first, then in .tools/bin (ignored by Git):
  syntax  luac5.1, luac, .tools/bin/luac5.1      runner  lua5.1, lua, .tools/bin/lua5.1, .tools/bin/glua
Real Lua 5.1 enforces the 60-upvalue and 200-local limits the engine's gopher-lua does not, so it is preferred. With no
Lua at all both Lua checks print "skipped: no Lua on this machine" (START-HERE.md has the one-line builds).
Never starts the engine. CI runs this same script. Exit 0 on PASS, 1 on FAIL.
"""
import argparse
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BIN = ROOT / ".tools" / "bin"
EXE = ".exe" if os.name == "nt" else ""
TAIL = 15  # output lines shown for a failing check


def run(cmd, timeout=600):
    """-> (exit code, combined output). A missing program or a timeout is a failure, not an exception."""
    env = dict(os.environ, PYTHONIOENCODING="utf-8")
    try:
        r = subprocess.run([str(c) for c in cmd], cwd=ROOT, capture_output=True, text=True, encoding="utf-8",
                           errors="replace", env=env, timeout=timeout)
    except FileNotFoundError as e:
        return 127, str(e)
    except subprocess.TimeoutExpired:
        return 124, f"timed out after {timeout} s"
    return r.returncode, (r.stdout or "") + (r.stderr or "")


def find(names, local=()):
    """First program on PATH from `names`, then the first existing file in .tools/bin from `local`."""
    for n in names:
        p = shutil.which(n)
        if p:
            return Path(p)
    for n in local:
        p = BIN / f"{n}{EXE}"
        if p.is_file():
            return p
    return None


def ruff():
    """ruff next to this Python (a venv), on PATH, or as a module."""
    scripts = Path(sys.executable).parent
    for p in (scripts / f"ruff{EXE}", scripts / "Scripts" / f"ruff{EXE}"):
        if p.is_file():
            return [p]
    p = shutil.which("ruff")
    if p:
        return [p]
    if run([sys.executable, "-c", "import ruff"])[0] == 0:
        return [sys.executable, "-m", "ruff"]
    return None


def lua_files():
    code, out = run(["git", "ls-files", "--cached", "--others", "--exclude-standard", "-z", "--", "*.lua"])
    if code == 0:
        return sorted({f for f in out.split("\0") if f and (ROOT / f).is_file()})
    # no Git (an unpacked source ZIP): the folders that hold the project's own Lua
    return sorted(p.relative_to(ROOT).as_posix() for d in ("external/mods", "tests", "woo/tools")
                  for p in (ROOT / d).rglob("*.lua"))


class Gate:
    def __init__(self):
        self.failures = []

    def verdict(self, name, ok, detail="", output=""):
        """ok: True (PASS), False (FAIL) or None (SKIP)."""
        word = {True: "PASS", False: "FAIL", None: "SKIP"}[ok]
        print(f"{word:<5}{name}" + (f": {detail}" if detail else ""), flush=True)
        if ok is False:
            self.failures.append(name)
            lines = [ln for ln in output.splitlines() if ln.strip()]
            for ln in lines[-TAIL:]:
                print(f"      | {ln}")

    def command(self, name, cmd, timeout=600, detail=""):
        t = time.monotonic()
        code, out = run(cmd, timeout)
        self.verdict(name, code == 0, detail or f"exit {code}, {time.monotonic() - t:.1f} s", out)
        return code == 0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--quick", action="store_true", help="skip the full unittest suite and the Lua test runs")
    a = ap.parse_args(argv)
    g = Gate()
    py = sys.executable
    print(f"gate: Python {sys.version.split()[0]} ({py}){' --quick' if a.quick else ''}")

    g.command("compileall", [py, "-m", "compileall", "-q", "woo/tools", "tests"])

    rf = ruff()
    if rf:
        g.command("ruff", [*rf, "check", "--select", "E9,F63,F7,F82", "woo/tools", "tests"])
    else:
        g.verdict("ruff", False, "not installed: pip install -r requirements.txt -r requirements-ci.txt")

    if a.quick:
        g.verdict("unittest", None, "skipped by --quick")
    else:
        code, out = run([py, "-m", "unittest", "discover", "-s", "tests"], timeout=1200)
        summary = next((ln for ln in reversed(out.splitlines()) if ln.startswith("Ran ")), "no test summary")
        g.verdict("unittest", code == 0, f"{summary}, {out.strip().splitlines()[-1] if out.strip() else ''}", out)

    code, out = run([py, "-W", "error::DeprecationWarning", "-c", "import PIL, PIL.Image, numpy"])
    if code:
        g.verdict("imaging", False, "Pillow/NumPy missing or deprecated: pip install -r requirements.txt", out)
    else:
        g.command("imaging", [py, "-W", "error::DeprecationWarning", "-m", "unittest",
                              "tests.test_tools_audit.Imaging", "tests.test_tools_audit.HealthRun"])

    g.command("selftest roster_analyzer", [py, "woo/tools/roster_analyzer.py", "--selftest"])
    g.command("selftest identity", [py, "woo/tools/identity.py"])
    if (ROOT / "data" / "select.def").is_file():  # a game install; a bare clone has no roster to check
        g.command("install", [py, "woo/tools/install_check.py"])
    else:
        g.verdict("install", None, "skipped: no data/select.def (not a game install)")

    luac = find(["luac5.1", "luac"], ["luac5.1"])
    runner = find(["lua5.1", "lua"], ["lua5.1", "glua"])
    files = lua_files()
    if luac:
        bad = [(f, out) for f in files for code, out in [run([luac, "-p", f], 60)] if code]
        g.verdict("lua syntax", not bad, f"{len(files) - len(bad)}/{len(files)} files ({luac.name} -p)",
                  "\n".join(out for _, out in bad))
    elif runner:
        with tempfile.TemporaryDirectory() as tmp:
            check = Path(tmp) / "loadcheck.lua"
            check.write_text("assert(loadfile(arg[1]))\n", encoding="utf-8")
            bad = [(f, out) for f in files for code, out in [run([runner, check, f], 60)] if code]
        g.verdict("lua syntax", not bad, f"{len(files) - len(bad)}/{len(files)} files (loadfile in {runner.name})",
                  "\n".join(out for _, out in bad))
    else:
        g.verdict("lua syntax", None, "skipped: no Lua on this machine")

    tests = sorted(p.relative_to(ROOT).as_posix() for p in (ROOT / "tests").glob("test_*.lua"))
    if a.quick:
        g.verdict("lua tests", None, "skipped by --quick")
    elif not runner:
        g.verdict("lua tests", None, "skipped: no Lua on this machine")
    else:
        for t in tests:
            g.command(f"lua {t}", [runner, t], timeout=300, detail=f"{runner.name}")
        if not tests:
            g.verdict("lua tests", None, "no tests/test_*.lua found")

    if g.failures:
        print("GATE: FAIL")
        print("failures: " + ", ".join(g.failures))
        return 1
    print("GATE: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
