"""Clash Watch engine check: real matches through run_match.py, judged from the brain log.

usage: python woo/tools/clash_check.py --quick | --teams | --fault | --live | --menu | --menu-flow | --pick-flow | --select-flow | --menu-full
                                      [--shots] [--json] [--jobs 2] [--seed 3]
       python woo/tools/clash_check.py --show [--size 6] [--seed N]

--quick  1v1 matches across tiers and personas, a fighter with an empty move list (fallback kit) and an
         explicit sidecar kit (tests/fixtures/clash_kit.lua laid over a real fighter).
--teams  2v2 canon duo vs rivals, 4v4 one-series team vs mixed, and a 6v6 (Team 7 and friends against the
         Akatsuki; fighters 5 and 6 of a side ride the stage's attached slots): resonance, follow-ups, a fated
         clash, a knock-out of an attached fighter and a round result.
--live   BATTLE: LIVE (the default): a 2v2, a 4v4 and a 6v6 where everyone fights at once in duels. Each must
         form duels, re-pair them (mix-up), knock fighters out for real (an attached one in the 6v6) and end
         with a winner. --quick, --teams and --fault run BATTLE: TURNS.
--fault  a 6v6 whose players 1-8 on one side are weak and whose attached fighters are strong, so a fighter
         is held down for its side; the first scene after the hold raises an injected error. The round must
         still end with a winner (the fight is handed back to the engine).
--menu   boots the player's motif (an unchanged copy, small select list) and screenshots the main menu with
         CLASH WATCH 6V6, CLASH WATCH PICK and WATCH selected; checks each arms the director (or does not).
         --menu-full does the same with the whole roster (slow boot).
--menu-flow  picks CLASH WATCH 6V6 the way the menu loop does and plays the launched 6v6 (BATTLE: LIVE) to its result.
--pick-flow  arms CLASH WATCH PICK, hands launchFight the select screen's result (2 vs 2), plays a scripted
         setup screen (BATTLE LIVE, SET PAIRS 1>2 2>1, lineup AS PICKED) and plays the fight out: exactly 2v2,
         the set duels hold while all four stand, setup screen frames in the contact sheet.
--select-flow  CLASH WATCH PICK through the real select screen, driven by scripted presses of the screen's own
         keys: the team menu offers only SIZE, side 1 asks for 8 and gets 6, side 2 takes 3, nine fighters
         are picked and the fight that launches is a 6v3 live battle.
--shots  team and fault runs save frames at the scene moments; one contact sheet per run goes to
         artifacts/clash/<run>.jpg (about 1920 px wide).
--show   one seeded lore-team fight in a normal window with sound at normal speed (run_match --visible);
         prints what it launched.
Every match must end with a winner, no engine panic, no CLASH ERROR, a bounded round length and no storm of
watchdog cuts. Never more than 2 engines at once. Exits 1 with a "failures" list on any failure.
"""
import argparse
import json
import re
import subprocess
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TOOLS = ROOT / "woo" / "tools"
sys.path.insert(0, str(TOOLS))
PREFIX = "MATCH_RESULT: "
BOX = ROOT / "woo" / "test" / "clash-check"

QUICK = [
    {"name": "t3-rushdown-vs-t5-rushdown", "p": ["chars_fix/Naruto/Naruto.def", "chars_fix/Luffy/Luffy.def"]},
    {"name": "fated-rivals-t3-vs-t4", "p": ["chars_fix/Sasuke Final/Sasuke Final.def", "chars_fix/Itachi/Itachi.def"],
     "expect": ["fated"]},
    {"name": "empty-movelist-fallback-kit", "p": ["chars_fix/Grayroad/Grayroad.def", "chars_fix/Usopp/Usopp.def"],
     "expect": ["fallback"]},
    {"name": "t5-effortless-vs-t4-berserker", "p": ["chars_fix/Aizen/Aizen.def", "chars_fix/Kisame/Kisame.def"]},
    {"name": "explicit-sidecar-kit", "p": ["chars_fix/Ichigo/Ichigo.def", "chars_fix/ZoroRoronoa/ZoroRoronoa.def"],
     "kit": {1: "tests/fixtures/clash_kit.lua"}, "expect": ["explicit"]},
]
TEAMS = [
    # follow-ups are a 65% roll per won clash, so they are required across the team suite (TEAM_EXPECT), not per case
    {"name": "2v2-canon-duo-vs-akatsuki", "tmode": 1, "expect": ["resonance", "fated"],
     "p": ["chars_fix/Naruto/Naruto.def", "chars_fix/Pain NZC/Pain NZC.def",
           "chars_fix/Sasuke Final/Sasuke Final.def", "chars_fix/Itachi/Itachi.def"]},
    {"name": "4v4-straw-hats-vs-mixed", "tmode": 1, "expect": ["resonance"],
     "p": ["chars_fix/Luffy/Luffy.def", "chars_fix/GokuSS3/GokuSS3.def",
           "chars_fix/ZoroRoronoa/ZoroRoronoa.def", "chars_fix/VegetaGT/VegetaGT.def",
           "chars_fix/Sanji/Sanji.def", "chars_fix/Ichigo/Ichigo.def",
           "chars_fix/Nami/Nami.def", "chars_fix/Aizen/Aizen.def"]},
]
KONOHA = ["chars_fix/Naruto/Naruto.def", "chars_fix/Sasuke Final/Sasuke Final.def", "chars_fix/J'Sakura/J'Sakura.def",
          "chars_fix/Minato Kcm/Minato Kcm.def", "chars_fix/G6_Kakashi_Kid/G6_Kakashi_Kid.def", "chars_fix/GaaraWar/GaaraWar.def"]
AKATSUKI = ["chars_fix/Itachi/Itachi.def", "chars_fix/Pain NZC/Pain NZC.def", "chars_fix/Kisame/Kisame.def",
            "chars_fix/Konan/Konan.def", "chars_fix/Deidara/Deidara.def", "chars_fix/Sasori Puppet/Sasori Puppet.def"]
TEAMS.append({"name": "6v6-team7-vs-akatsuki", "teams": [KONOHA, AKATSUKI],
              "expect": ["resonance", "fated", "six", "attached_ko"]})
# players 1-8 of side 1 are tier 2 and its attached fighters tier 6, against six tier-6 fighters: side 1's
# focusEngine = 1 sends every foe at side 1's players 1-8, so the last of them is held down while its attached teammates fight on
KIDS = ["chars_fix/G6_Naruto_Kid_1_Tail/G6_Naruto_Kid_1_Tail.def", "chars_fix/G6_Sasuke_Kid_CS2/G6_Sasuke_Kid_CS2.def",
        "chars_fix/Sakura/Sakura.def", "chars_fix/G6_Kakashi_Kid/G6_Kakashi_Kid.def",
        "chars_fix/Naruto Baryon Final/Naruto Baryon Final.def", "chars_fix/Sasuke Rinnegan Final/Sasuke Rinnegan Final.def"]
GODS = ["chars_fix/Goku OP/Goku OP.def", "chars_fix/VEGETA Omni God/VEGETA Omni God.def", "chars_fix/Beast Gohan/Beast Gohan.def",
        "chars_fix/Goku Omni Good/Goku Omni Good.def", "chars_fix/Yamcha_UI/Yamcha_UI.def", "chars_fix/Goku OP SSJ Blue/Goku OP SSJ Blue.def"]
LIVE = [
    # two rounds: the director's module table lives across rounds, so round 2 must start clean (camera free, duels anew)
    {"name": "live-2v2", "tmode": 1, "battle": "live", "rounds": 2, "expect": ["duels", "live_ko", "round2"],
     "p": ["chars_fix/Naruto/Naruto.def", "chars_fix/Pain NZC/Pain NZC.def",
           "chars_fix/Sasuke Final/Sasuke Final.def", "chars_fix/Itachi/Itachi.def"]},
    dict(TEAMS[1], name="live-4v4-straw-hats-vs-mixed", battle="live", expect=["duels", "switch", "live_ko"]),
    {"name": "live-6v6-team7-vs-akatsuki", "teams": [KONOHA, AKATSUKI], "battle": "live",
     "expect": ["six", "duels", "switch", "live_ko", "live_attached_ko"]},
]
FAULT = {"name": "6v6-hold-fault", "teams": [KIDS, GODS], "fault": "afterHold", "focus": 1, "expect": ["six", "hold"]}
TEAM_EXPECT = ["resonance", "followup", "fated"]
# round length caps in ticks at normal speed (60 per second)
CAP_TICKS = {1: 3 * 60 * 60, 2: 4 * 60 * 60, 3: 6 * 60 * 60, 4: 8 * 60 * 60, 5: 9 * 60 * 60, 6: 10 * 60 * 60}
SHEETS = ROOT / "artifacts" / "clash"
WATCHDOG_STORM = 3  # more watchdog cuts than this in one round is a failure


def loader(name, case):
    """A tiny --module loader: Clash Watch on even without run_match.py --clash, plus test aids."""
    path = BOX / f"{name}.lua"
    lines = ["WOO_CLASH_FORCE = true"]
    if case.get("teams"):
        sides = ", ".join("{" + ", ".join(lua_str(d) for d in side) + "}" for side in case["teams"])
        lines.append(f"WOO_CLASH_TEAMS = {{{sides}}}")
    if case.get("auto"):
        lines.append(f"WOO_CLASH_AUTO = {{size = {int(case['auto']['size'])}, seed = {int(case['auto']['seed'])}}}")
    if case.get("fault"):
        focus = f", focusEngine = {int(case['focus'])}" if case.get("focus") else ""
        lines.append(f"WOO_CLASH_FAULT = {{{case['fault']} = true{focus}}}")
    if case.get("shots"):
        lines.append(f"WOO_CLASH_SHOTS = {int(case['shots'])}")
    if case.get("battle"):
        lines.append(f"WOO_CLASH_SETUP = {{battle = '{case['battle']}'}}")
    if case.get("kit"):
        kits = ", ".join(f"[{pn}] = '{f}'" for pn, f in case["kit"].items())
        lines.append(f"WOO_CLASH_KITFILE = {{{kits}}}")
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return path.relative_to(ROOT).as_posix()


def lua_str(s):
    return '"' + s.replace("\\", "/").replace('"', '\\"') + '"'


def players_of(case):
    """run_match needs --p1/--p2; a team case names its first fighters and the loader fields the rest."""
    if case.get("teams"):
        return [case["teams"][0][0], case["teams"][1][0]]
    return case["p"]


def team_size(case):
    if case.get("teams"):
        return max(len(t) for t in case["teams"])
    return (len(case["p"]) + 1) // 2


def has_clash_flag():
    out = subprocess.run([sys.executable, str(TOOLS / "run_match.py"), "--help"], capture_output=True, text=True, cwd=ROOT, check=False)
    return "--clash" in out.stdout


def run_case(case, seed, clash_flag, timeout):
    name = "clash-check-" + case["name"]
    log = f"woo/logs/{name}.log"
    (ROOT / log).unlink(missing_ok=True)
    shots = ROOT / "woo" / "test" / name / "shots"
    if case.get("shots") and shots.exists():
        for f in shots.glob("*.png"):
            f.unlink()
    args = [sys.executable, str(TOOLS / "run_match.py"), "--rounds", str(case.get("rounds", 1)), "--speed", "1", "--time", "99",
            "--timeout", str(timeout), "--box", name, "--log", log, "--module", loader(name, case)]
    if case.get("shots"):
        args += ["--shot1", "999999"]  # full-size window so the frames are 1920x1080 (the shot itself never fires)
    for i, p in enumerate(players_of(case), 1):
        args += [f"--p{i}", p]
    if case.get("tmode") is not None:
        args += ["--tmode1", str(case["tmode"]), "--tmode2", str(case["tmode"])]
    if clash_flag:
        args += ["--clash", "--seed", str(seed)]
    t0 = time.time()
    child = subprocess.run(args, capture_output=True, text=True, cwd=ROOT, encoding="utf-8", errors="replace", check=False)
    wall = time.time() - t0
    text = child.stdout + child.stderr
    logtext = (ROOT / log).read_text(encoding="utf-8", errors="replace") if (ROOT / log).exists() else ""
    r = judge(case, child.returncode, text, logtext, wall)
    if case.get("shots"):
        r["sheet"] = contact_sheet(shots, case["name"], logtext)
    return r


def native_winner(text):
    """The engine's own match stats (printed by run_match even when it fails the run): the side with a win."""
    m = re.search(r'\["Wins"\] => table:[^\n]*\{([^}]+)\}', text)
    if not m:
        return None
    wins = {int(side): int(n) for side, n in re.findall(r"\[(\d+)\] => (\d+)", m.group(1))}
    best = [side for side, n in wins.items() if n > 0 and side in (1, 2)]
    return best[0] if len(best) == 1 else None


def judge(case, code, text, logtext, wall):
    size = team_size(case)
    faulty = bool(case.get("fault"))
    r = {"name": case["name"], "fighters": 2 * size if case.get("teams") else len(case["p"]), "wall_s": round(wall, 1), "failures": []}
    fail = r["failures"].append
    res = [ln[len(PREFIX):] for ln in text.splitlines() if ln.startswith(PREFIX)]
    winner = None
    clash = [ln for ln in logtext.splitlines() if " CLASH " in ln]
    errors = [ln for ln in clash if " CLASH ERROR " in ln]
    if code != 0 and not (faulty and errors):
        fail(f"run_match exit {code}: " + " | ".join(ln for ln in text.splitlines()[-6:] if ln.strip())[:400])
    if res:
        try:
            rounds = json.loads(res[0]).get("rounds") or []
            winner = rounds[0] if rounds else None
            r["round_winners"] = rounds
            if len(rounds) < case.get("rounds", 1):
                fail(f"expected {case.get('rounds', 1)} rounds, the engine reported {rounds}")
        except ValueError:
            pass
    if winner is None and faulty:
        winner = native_winner(text)  # run_match refuses a run with a CLASH ERROR line; the engine still decided it
    r["winner_side"] = winner
    if winner not in (1, 2):
        fail(f"no winner (rounds result {winner!r})")
    if "ENGINE PANIC" in text:
        fail("engine panic")
    if faulty:
        if not any("injected fault" in ln for ln in errors):
            fail("the injected fault never fired (no hold happened?)")
        if any(" CLASH ERROR " in ln and "injected fault" not in ln for ln in clash):
            fail("director error besides the injected one: " + next(ln for ln in errors if "injected fault" not in ln)[20:300])
    elif errors:
        fail("director error: " + errors[0][20:300])
    if not any("CLASH SELFTEST PASS" in ln for ln in clash):
        fail("rules self-test did not log PASS")
    if case.get("battle") == "live":
        return judge_live(case, r, fail, clash, size)
    if not any(" CLASH take " in ln for ln in clash):
        fail("the director never took the fight")
    rel = [re.search(r"release \(([^)]*)\) after (\d+) ticks: scenes (\d+) watchdog (\d+) perf avg ([\d.]+) ms max ([\d.]+) ms", ln)
           for ln in clash]
    rel = [m for m in rel if m]
    if rel:
        m = rel[-1]
        r.update({"release": m.group(1), "round_ticks": int(m.group(2)), "round_s_at_60fps": round(int(m.group(2)) / 60, 1),
                  "scenes": int(m.group(3)), "watchdog": int(m.group(4)),
                  "director_ms_avg": float(m.group(5)), "director_ms_max": float(m.group(6))})
        if m.group(1) != ("error" if faulty else "round over"):
            fail(f"director released for '{m.group(1)}', not at the round's end")
        if int(m.group(4)) > WATCHDOG_STORM:
            fail(f"watchdog storm: {m.group(4)} scenes cut")
        if int(m.group(2)) > CAP_TICKS.get(size, CAP_TICKS[4]):
            fail(f"round too long: {m.group(2)} ticks")
    else:
        fail("no director release line (round never ended under the director)")
    perf = [ln for ln in clash if "perf phase max" in ln]
    if perf:
        r["perf_phases"] = perf[-1].split("perf phase max: ", 1)[1][:400]
    r["ko_slow"] = sum("setLife route slow" in ln for ln in clash)
    r["time_over_fallback"] = sum(": time over" in ln for ln in clash)
    found = {
        "resonance": any(" CLASH resonance " in ln for ln in clash),
        "followup": any(re.search(r" CLASH followup P\d", ln) for ln in clash),
        "assist": any(re.search(r" CLASH assist P\d", ln) for ln in clash),
        "fated": any(" FATED " in ln for ln in clash),
        "fallback": any(re.search(r" CLASH fighter P\d .* fallback ", ln) for ln in clash),
        "explicit": any(re.search(r" CLASH fighter P\d .* explicit ", ln) for ln in clash),
        "six": any(" fighters 12 (6v6) " in ln for ln in clash),
        "attached_ko": any(re.search(r" CLASH ko P(9|10|11|12) down .*\(attached\)", ln) for ln in clash),
        "hold": any(" CLASH hold P" in ln for ln in clash),
    }
    r["seen"] = sorted(k for k, v in found.items() if v)
    for want in case.get("expect", []):
        if not found.get(want):
            fail(f"expected a '{want}' event in the log")
    return r


def live_found(clash):
    return {
        "resonance": any(" CLASH resonance " in ln for ln in clash),
        "fated": any(" CLASH moment fated " in ln for ln in clash),
        "six": any(" fighters 12 (6v6) " in ln for ln in clash),
        "duels": any(" CLASH duels start " in ln for ln in clash),
        "switch": any(re.search(r" CLASH duels (switch|rotate) ", ln) for ln in clash),
        "live_ko": any(" CLASH moment ko " in ln for ln in clash),
        "live_attached_ko": any(re.search(r" CLASH moment ko P(9|10|11|12) ", ln) for ln in clash),
        "hold": any(" CLASH hold P" in ln for ln in clash),
        "super": any(" CLASH moment super " in ln for ln in clash),
        "clash": any(" CLASH moment clash " in ln for ln in clash),
        "guardbreak": any(" CLASH moment guardbreak " in ln for ln in clash),
        "round2": any(" CLASH live take round 2 " in ln for ln in clash),
    }


def judge_live(case, r, fail, clash, size):
    """BATTLE: LIVE: everyone fights at once; the round ends by real knock-outs under the live director."""
    if not any(" CLASH live take " in ln for ln in clash):
        fail("the live director never took the fight")
    rel = [re.search(r"live release \(([^)]*)\) after (\d+) ticks: switches (\d+) focus (\d+) holds (\d+) passes (\d+) rushes (\d+) "
                     r"sudden (\d+) moments (.*)$", ln)
           for ln in clash]
    rel = [m for m in rel if m]
    takes = sum(1 for ln in clash if " CLASH live take " in ln)
    if takes != len(rel):
        fail(f"{takes} live takes but {len(rel)} releases (a round was taken twice or never released)")
    for m in rel[:-1]:
        if m.group(1) != "round over":
            fail(f"live director released for '{m.group(1)}' in an earlier round")
        if int(m.group(4)) < 1:
            fail("an earlier round's camera never cut once")
    if rel:
        m = rel[-1]
        if len(rel) > 1 and int(m.group(4)) < 2:
            fail(f"round {len(rel)} camera cut only {m.group(4)} times (stale focus lock from the round before?)")
        r.update({"release": m.group(1), "round_ticks": int(m.group(2)), "round_s_at_60fps": round(int(m.group(2)) / 60, 1),
                  "switches": int(m.group(3)), "focus_cuts": int(m.group(4)), "holds": int(m.group(5)),
                  "passes": int(m.group(6)), "rushes": int(m.group(7)), "sudden": int(m.group(8)), "moments": m.group(9)})
        if m.group(1) != "round over":
            fail(f"live director released for '{m.group(1)}', not at the round's end")
        if int(m.group(2)) > CAP_TICKS.get(size, CAP_TICKS[4]):
            fail(f"round too long: {m.group(2)} ticks")
    else:
        fail("no live release line (round never ended under the live director)")
    perf = [re.search(r"live perf avg ([\d.]+) ms max ([\d.]+) ms slow (\d+)", ln) for ln in clash]
    perf = [m for m in perf if m]
    if perf:
        r["director_ms_avg"], r["director_ms_max"] = float(perf[-1].group(1)), float(perf[-1].group(2))
        if r["director_ms_avg"] > 2.0:
            fail(f"live director too slow: {r['director_ms_avg']} ms a tick on average")
    found = live_found(clash)
    r["seen"] = sorted(k for k, v in found.items() if v)
    for want in case.get("expect", []):
        if not found.get(want):
            fail(f"expected a '{want}' event in the log")
    return r


def contact_sheet(shots, name, logtext):
    """One JPEG (about 1920 px wide) of a run's frames, each labelled with the scene moment from the log."""
    from PIL import Image, ImageDraw, ImageFont
    frames = sorted(shots.glob("*.png"), key=lambda p: p.stat().st_mtime)
    if not frames:
        return None
    kinds = [m.group(1) for m in re.finditer(r" CLASH shot \d+ (\S+) scene", logtext)]
    cols = 4
    tw, th = 480, 270
    rows = (len(frames) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * tw, rows * (th + 22)), (12, 12, 16))
    draw = ImageDraw.Draw(sheet)
    try:
        font = ImageFont.truetype("arial.ttf", 16)
    except OSError:
        font = ImageFont.load_default()
    for i, f in enumerate(frames):
        with Image.open(f) as im:
            thumb = im.convert("RGB").resize((tw, th))
        x, y = (i % cols) * tw, (i // cols) * (th + 22)
        sheet.paste(thumb, (x, y + 22))
        draw.text((x + 6, y + 3), f"{i:02d} {kinds[i] if i < len(kinds) else f.stem}", fill=(255, 214, 90), font=font)
    SHEETS.mkdir(parents=True, exist_ok=True)
    out = SHEETS / f"{name}.jpg"
    sheet.save(out, quality=82)
    return out.relative_to(ROOT).as_posix()


MENU_LUA = r"""-- clash_check.py menu harness. Points the main menu cursor at CLASH WATCH 6V6, CLASH WATCH PICK and WATCH
-- in turn and shoots each, then dispatches each item the way the menu loop does and reports whether the
-- director was armed. FLOW = true instead launches CLASH WATCH 6V6 and plays it to the result.
local FLOW = __FLOW__
local PICK = __PICK__
local SELECT = __SELECT__
if FLOW then WOO_CLASH_SHOTS = 40 end
if SELECT then WOO_CLASH_SETUP_KEYS = {'ok'} end
if PICK then
	-- the setup screen: BATTLE stays LIVE, MATCHUPS to SET PAIRS, LINEUP to AS PICKED, pair 1 to foe 2, pair 2 to foe 1, START
	WOO_CLASH_SETUP_KEYS = {'down', 'down', 'right', 'right', 'down', 'right', 'down', 'right', 'down', 'right', 'down', 'ok'}
	WOO_CLASH_SETUP_SHOTS = {4, 28, 60, 86}
end
local want, n = {'clashwatch', 'clashpick', 'watch'}, 0
local calc = main.f_menuCommonCalc
local function find(t, key) for i, v in ipairs(t) do if v.itemname == key then return i end end end
local function stubInput()
	-- nothing was pressed in this boot, so there is no last input controller for the WATCH handler to remap
	local glic = getLastInputController
	getLastInputController = function() local ok, v = pcall(glic) if ok and type(v) == 'number' and v >= 1 then return v end return 1 end
end
local function report(t)
	local D = package.loaded['external.mods.woo_clash']
	local ci, pi, wi = find(t, 'clashwatch'), find(t, 'clashpick'), find(t, 'watch')
	local out = {}
	stubInput()
	if type(D) == 'table' and ci and pi and wi then
		main.f_default() -- the menu loop resets these tables before it dispatches an item
		local f = main.t_itemname.clashwatch(t, ci)
		out[#out + 1] = string.format('clashwatch armed=%s mode=%s launcher=%s', tostring(D.armed), tostring(gameMode()), tostring(f == D.launchAuto))
		main.f_default()
		main.t_itemname.clashpick(t, pi)
		out[#out + 1] = string.format('clashpick armed=%s mode=%s pick=%s', tostring(D.armed), tostring(gameMode()), tostring(D.pick))
		main.f_default()
		main.t_itemname.watch(t, wi)
		out[#out + 1] = string.format('watch armed=%s mode=%s', tostring(D.armed), tostring(gameMode()))
	else
		out[#out + 1] = 'no module or items: ' .. tostring(type(D)) .. ' ' .. tostring(ci) .. ' ' .. tostring(pi) .. ' ' .. tostring(wi)
	end
	print('CLASHCHECK ' .. table.concat(out, '; '))
end
local function flow(t)
	local ci = find(t, 'clashwatch')
	stubInput()
	main.f_default()
	local f = main.t_itemname.clashwatch(t, ci)
	print('CLASHCHECK flow launching ' .. tostring(type(f)))
	io.stdout:flush()
	f()
	print('CLASHCHECK flow done winner=' .. tostring(getWinnerTeam()))
end
local function pickFlow(t)
	local pi = find(t, 'clashpick')
	stubInput()
	main.f_default()
	main.t_itemname.clashpick(t, pi)
	print('CLASHCHECK pick armed numTurns=' .. tostring(main.numTurns and main.numTurns[2]))
	io.stdout:flush()
	start.f_selectReset(true)
	main.t_availableChars = main.f_tableCopy(start.f_getOrderChars())
	main.f_saveBaseRemapInput()
	main.t_baseRemapInput = main.t_baseRemapInput or {}
	-- what Watch mode's select screen leaves behind for a 2 vs 2 SIMUL pick; launchFight runs the hooks
	launchFight{p1char = {'chars_fix/Naruto/Naruto.def', 'chars_fix/Luffy/Luffy.def'},
		p2char = {'chars_fix/Itachi/Itachi.def', 'chars_fix/Pain NZC/Pain NZC.def'},
		p1numchars = 2, p2numchars = 2, p1teammode = 'simul', p2teammode = 'simul',
		stage = 'stages/Amegakure 1.0.def', vsscreen = false, victoryscreen = false, continue = false}
	print('CLASHCHECK flow done winner=' .. tostring(getWinnerTeam()))
end
local function selectFlow(t)
	-- the real select screen, driven by scripted presses of the screen's own keys: side 1 presses + six times
	-- from the default 2 (the size must stop at 6), side 2 once (3); nine different fighters are picked, then
	-- the stage, then the setup screen starts the fight as it comes (BATTLE LIVE)
	local pi = find(t, 'clashpick')
	stubInput()
	main.f_default()
	local f = main.t_itemname.clashpick(t, pi)
	main.motif.victoryscreen, main.motif.continuescreen = false, false -- the match returns to the menu directly
	local si = motif.select_info
	local F, scripted, now, presses, shots, last, confirmed = 0, true, {}, {0, 0}, 0, -99, {}
	local homed = {}
	-- state-driven, one press every 10 frames: Watch mode asks side 2's team size after side 1 has picked
	local want = {8, 3} -- presses of add from the default 2: side 1 must stop at 6
	local function plan()
		now = {}
		if F - last < 10 or F < 40 then return end
		last = F
		for side = 1, 2 do
			local p, tm = start.p[side], si['p' .. side].teammenu
			if not p.teamEnd then
				if presses[side] < want[side] - (side == 2 and 2 or 0) then
					presses[side] = presses[side] + 1
					now[tm.add.key] = true
				elseif shots < side then
					shots = side
					now.shot = true
				else
					now[tm.done.key] = true
				end
				return
			elseif not p.selEnd then
				-- confirm until the pick lands (a fighter still loading refuses it), then step right (a picked
				-- fighter is reserved)
				-- the test grid holds nine fighters in its first row, far from the motif's start cell
				local c = p.t_selCmd and p.t_selCmd[1] and start.c[p.t_selCmd[1].player]
				if c and not homed[side] then
					homed[side] = true
					c.selX, c.selY, c.cell = 0, 0, 0
					if side == 2 then c.selX, c.cell = 6, 6 end
					return
				end
				local got = #(p.t_selected or {})
				for _, m in ipairs(p.t_selTemp or {}) do if m.slotConfirmed then got = got + 1 end end
				if got > (confirmed[side] or 0) then
					confirmed[side] = got
					now[si.cell.right.key] = true
				else
					now.pick = true
				end
				return
			end
		end
		if shots < 3 then shots = 3 now.shot = true return end
		now[si.done.key], now[si.p1.palmenu.done.key], now[si.p2.palmenu.done.key] = true, true, true
	end
	local function fires(key) return scripted and now[key] == true end
	local palCalls = 0
	local gi, pal, tick = getInput, main.f_btnPalNo, main.f_preloadTick
	main.f_preloadTick = function(...)
		F = F + 1
		if scripted and F % 120 == 0 then
			local s1, s2 = start.p[1], start.p[2]
			print(string.format('CLASHCHECK select trace F %d team %s %s sel %s %s turns %s %s chars %s %s picked %d %d', F,
				tostring(s1.teamEnd), tostring(s2.teamEnd), tostring(s1.selEnd), tostring(s2.selEnd), tostring(s1.numTurns),
				tostring(s2.numTurns), tostring(s1.numChars), tostring(s2.numChars), #(s1.t_selected or {}), #(s2.t_selected or {}))
				.. string.format(' palcalls %d cmds %d sel1 %s preload %s', palCalls, #(s1.t_selCmd or {}), tostring(start.c[1] and start.c[1].selRef),
				tostring(start.c[1] and start.c[1].selRef and getCharPreloadStatus(start.c[1].selRef))))
			io.stdout:flush()
		end
		if scripted and F > 4000 then
			print('CLASHCHECK select stuck: no setup screen after 4000 frames')
			io.stdout:flush()
			os.exit()
		end
		if scripted then plan() end
		if fires('shot') then screenshot() end
		return tick(...)
	end
	getInput = function(cmd, key) if scripted then return fires(key) end return gi(cmd, key) end
	main.f_btnPalNo = function(p) palCalls = palCalls + 1 if scripted then return fires('pick') and 1 or 0 end return pal(p) end
	local D = package.loaded['external.mods.woo_clash']
	local rs = D.runSetup
	D.runSetup = function(...)
		scripted = false -- the setup screen reads its own scripted keys
		print(string.format('CLASHCHECK select done frame %d sizes %d %d picked %d %d', F, start.p[1].numTurns or -1,
			start.p[2].numTurns or -1, #(start.p[1].t_selected or {}), #(start.p[2].t_selected or {})))
		io.stdout:flush()
		return rs(...)
	end
	-- after the match the mode loop opens the select screen again: report the result and leave
	local sfs, first = start.f_selectScreen, true
	start.f_selectScreen = function(...)
		if not first then
			print('CLASHCHECK flow done winner=' .. tostring(getWinnerTeam()))
			io.stdout:flush()
			os.exit()
		end
		first = false
		return sfs(...)
	end
	print('CLASHCHECK select flow start')
	io.stdout:flush()
	f()
	print('CLASHCHECK flow done winner=' .. tostring(getWinnerTeam()))
	io.stdout:flush()
end
main.f_menuCommonCalc = function(t, item, cursorPosY, moveTxt, sec, cursor)
	n = n + 1
	if n == 1 then print('CLASHCHECK menu loop entered') end
	local a, b, c = calc(t, item, cursorPosY, moveTxt, sec, cursor)
	local w = (PICK or SELECT) and 'clashpick' or (FLOW and 'clashwatch' or want[math.min(3, math.floor((n - 1) / 40) + 1)])
	for i, v in ipairs(t) do
		if v.itemname == w then c = i a = math.min(i, sec.menu.window.visibleitems) break end
	end
	if FLOW then
		if n == 30 then screenshot() end
		if n > 40 then
			local ok, e = pcall(SELECT and selectFlow or (PICK and pickFlow or flow), t)
			if not ok then print('CLASHCHECK flow error: ' .. tostring(e)) end
			os.exit()
		end
		return a, b, c
	end
	if n == 30 or n == 70 or n == 110 then screenshot() end
	if n > 125 then
		local ok, e = pcall(report, t)
		if not ok then print('CLASHCHECK report error: ' .. tostring(e)) end
		os.exit()
	end
	return a, b, c
end
"""


def run_menu(timeout, full=False, flow=False, pick=False, select=False):
    """Screenshot the main menu entries under the player's motif and check what each one arms.

    Default: a byte-for-byte copy of the motif folder with a small select.def (boots in seconds; the
    motif files themselves are never edited). full=True boots the player's config as is, which loads the
    whole roster before the menu appears and can take many minutes. flow=True launches CLASH WATCH 6V6 and
    plays it to the result.
    """
    import shutil

    import winpark
    flow = flow or pick or select
    box = ROOT / "woo" / "test" / ("clash-menu-full" if full else ("clash-select-flow" if select else ("clash-pick-flow" if pick else
                                   ("clash-menu-flow" if flow else "clash-menu"))))
    shots = box / "shots"
    shots.mkdir(parents=True, exist_ok=True)
    for p in shots.glob("*.png"):
        p.unlink()
    (box / "menu.lua").write_text(MENU_LUA.replace("__FLOW__", "true" if flow else "false")
                                  .replace("__PICK__", "true" if pick else "false")
                                  .replace("__SELECT__", "true" if select else "false"), encoding="utf-8")
    rel = box.relative_to(ROOT).as_posix()
    cfg = (ROOT / "save" / "config.ini").read_text(encoding="utf-8")
    sets = [("GameWidth", "1920"), ("GameHeight", "1080"), ("Fullscreen", "0"), ("Framerate", "60"),
            ("ScreenshotFolder", f"{rel}/shots/"), ("Modules", f"{rel}/menu.lua")]
    m = re.search(r"(?m)^Motif\s*=\s*(\S+)", cfg)
    motif_src = ROOT / (m.group(1) if m else "data/system.def")
    if not full:
        copy = box / "motif"
        if copy.exists():
            shutil.rmtree(copy)
        shutil.copytree(motif_src.parent, copy)
        chars = ["chars_fix/Naruto/Naruto.def", "chars_fix/Luffy/Luffy.def"]
        if pick:
            chars += ["chars_fix/Itachi/Itachi.def", "chars_fix/Pain NZC/Pain NZC.def"]
        if select:
            chars = KONOHA + AKATSUKI[:3]  # nine different fighters for a 6 vs 3 pick
        (copy / "select.def").write_text("[Characters]\r\n" + "".join(c + "\r\n" for c in chars)
                                         + "\r\n[ExtraStages]\r\nstages/Amegakure 1.0.def\r\n\r\n[Options]\r\n", encoding="utf-8")
        sets.append(("Motif", f"{rel}/motif/{motif_src.name}"))
    for key, val in sets:
        cfg = re.sub(rf"(?m)^{key}\s*=.*$", lambda _, k=key, v=val: f"{k} = {v}", cfg)
    (box / "config.ini").write_text(cfg, encoding="utf-8")
    # One boot shoots every item: the real config loads the whole roster before the menu appears, which
    # takes minutes on a large roster, so the wait is generous and ends as soon as the harness exits.
    args = [str(ROOT / "Ikemen_GO.exe"), "-config", f"{rel}/config.ini", "-windowed", "-nosound",
            "-woo.log", f"{rel}/brain.log"]
    (box / "brain.log").unlink(missing_ok=True)
    with open(box / "stdout.txt", "wb") as out:  # module loading and Lua errors print here
        proc = subprocess.Popen(args, cwd=ROOT, stdout=out, stderr=subprocess.PIPE, env=winpark.no_focus_env())
        winpark.park(proc)
        err = []
        threading.Thread(target=lambda: err.extend(proc.stderr), daemon=True).start()
        t0 = time.time()
        while proc.poll() is None and time.time() - t0 < timeout:
            if any(b"Panic:" in ln for ln in err):
                break
            time.sleep(0.5)
        timed_out = proc.poll() is None
        if timed_out:
            proc.kill()
        proc.wait()
    new = sorted(shots.glob("*.png"), key=lambda p: p.stat().st_mtime)
    rels = [p.relative_to(ROOT).as_posix() for p in new]
    panic = [ln.decode("utf-8", "replace").rstrip() for ln in err if ln.strip()]
    log = (box / "brain.log").read_text(encoding="utf-8", errors="replace") if (box / "brain.log").exists() else ""
    added = "menu entry true" in log
    stdout = (box / "stdout.txt").read_text(encoding="utf-8", errors="replace") if (box / "stdout.txt").exists() else ""
    entered = "CLASHCHECK menu loop entered" in stdout
    name = "menu-full" if full else ("select-flow" if select else ("pick-flow" if pick else ("menu-flow" if flow else "menu")))
    r = {"name": name, "motif": motif_src.relative_to(ROOT).as_posix(), "boot_s": round(time.time() - t0, 1),
         "timed_out": timed_out, "menu_entry_logged": added, "failures": []}
    fail = r["failures"].append
    if any("Panic:" in ln for ln in panic):
        fail("engine panic: " + " | ".join(panic[-8:])[:600])
    if not added:
        fail("woo_clash did not log 'menu entry true' under the real motif")
    r["menu_loop_entered"] = entered
    if not entered:
        fail("the main menu loop was never entered")
    if flow:
        r["shots"] = len(rels)
        done = re.search(r"CLASHCHECK flow done winner=(-?\d+)", stdout)
        bad = re.search(r"CLASHCHECK flow error: (.*)", stdout)
        r["winner_side"] = int(done.group(1)) if done else None
        clash = [ln for ln in log.splitlines() if " CLASH " in ln]
        launch = [ln for ln in clash if " CLASH launch " in ln]
        r["launch"] = launch[-1].split(" CLASH ", 1)[1][:400] if launch else None
        rel_line = [ln for ln in clash if " CLASH release (" in ln or " CLASH live release (" in ln]
        r["release"] = rel_line[-1].split(" CLASH ", 1)[1][:200] if rel_line else None
        if bad:
            fail("flow error: " + bad.group(1)[:300])
        if select:
            return select_verdict(r, fail, clash, launch, rel_line, shots, log, stdout)
        if pick:
            return pick_verdict(r, fail, clash, launch, rel_line, shots, log)
        if not launch or "menu lore" not in launch[-1]:
            fail("CLASH WATCH 6V6 did not launch lore teams")
        if not any(" fighters 12 (6v6) " in ln for ln in clash):
            fail("the menu launch did not field 6v6")
        if not rel_line or "round over" not in rel_line[-1]:
            fail("the director did not hold the fight to the round's end")
        if any(" CLASH ERROR " in ln for ln in clash):
            fail("director error: " + next(ln for ln in clash if " CLASH ERROR " in ln)[20:300])
        if r["winner_side"] not in (1, 2):
            fail(f"no winner from the menu launch ({r['winner_side']!r})")
        r["sheet"] = contact_sheet(shots, "menu-flow-6v6", log)
        return r
    r["shots"] = {"clashwatch": rels[:1], "clashpick": rels[1:2], "watch": rels[2:3]}
    armed = re.search(r"CLASHCHECK clashwatch armed=(\w+) mode=(\w+) launcher=(\w+); clashpick armed=(\w+) mode=(\w+) pick=(\w+); "
                      r"watch armed=(\w+)", stdout)
    r["armed"] = armed.group(0) if armed else None
    if not rels:
        fail("no screenshot of the CLASH WATCH entries")
    ok = armed and armed.groups() == ("true", "watch", "true", "true", "watch", "true", "false")
    if entered and not ok:
        fail("the CLASH WATCH entries did not arm the director as expected (or WATCH did): "
             + (armed.group(0) if armed else "no CLASHCHECK report"))
    r["sheet"] = contact_sheet(shots, "menu", log)
    return r


def select_verdict(r, fail, clash, launch, rel_line, shots, log, stdout):
    """CLASH WATCH PICK through the real select screen: SIZE only, sizes 6 (capped) and 3, a 6v3 live battle."""
    menu = [ln for ln in clash if " CLASH pick: team menu SIZE 1-6" in ln]
    if not menu:
        fail("the select screen did not show the SIZE team menu (no 'pick: team menu SIZE 1-6' line)")
    done = re.search(r"CLASHCHECK select done frame (\d+) sizes (-?\d+) (-?\d+) picked (\d+) (\d+)", stdout)
    r["select"] = done.group(0)[len("CLASHCHECK "):] if done else None
    if not done:
        fail("the scripted select screen never reached the setup screen")
    elif done.groups()[1:] != ("6", "3", "6", "3"):
        fail("team sizes or picks wrong (want sizes 6 and 3, 6 and 3 picked): " + done.group(0))
    chosen = [ln for ln in clash if " CLASH setup chosen: " in ln]
    r["setup"] = chosen[-1].split(" CLASH ", 1)[1][:200] if chosen else None
    if not chosen or "battle live" not in chosen[-1]:
        fail("one confirm press on the setup screen must start the fight as LIVE: " + str(r["setup"]))
    if not launch or " pick 6v3 " not in launch[-1]:
        fail("CLASH WATCH PICK did not field the 6 vs 3 picked: " + str(r["launch"]))
    if not any(" fighters 9 (6v3) " in ln for ln in clash):
        fail("the live battle did not hold 9 fighters (6v3)")
    if not rel_line or "round over" not in rel_line[-1]:
        fail("the director did not hold the fight to the round's end")
    if any(" CLASH ERROR " in ln for ln in clash):
        fail("director error: " + next(ln for ln in clash if " CLASH ERROR " in ln)[20:300])
    if r["winner_side"] not in (1, 2):
        fail(f"no winner from the select launch ({r['winner_side']!r})")
    r["sheet"] = contact_sheet(shots, "select-flow-6v3", log)
    return r


def pick_verdict(r, fail, clash, launch, rel_line, shots, log):
    """CLASH WATCH PICK: the 2 vs 2 picked stays 2 vs 2, the scripted setup is applied and the pairs hold."""
    chosen = [ln for ln in clash if " CLASH setup chosen: " in ln]
    r["setup"] = chosen[-1].split(" CLASH ", 1)[1][:200] if chosen else None
    if not chosen or "battle live, teams as picked, matchups pairs, lineup order, pairs 1>2 2>1" not in chosen[-1]:
        fail("the scripted setup screen did not produce SET PAIRS 1>2 2>1 with the lineup as picked: " + str(r["setup"]))
    if not launch or " pick 2v2 " not in launch[-1]:
        fail("CLASH WATCH PICK did not field exactly the 2 vs 2 picked: " + str(r["launch"]))
    if not any(" fighters 4 (2v2) " in ln for ln in clash):
        fail("the fight did not hold 4 fighters (2v2)")
    if not any(" CLASH setup: battle live, matchups pairs, lineup order" in ln for ln in clash):
        fail("the fight did not run live with the chosen setup")
    # P1 (side 1 slot 1) duels P4 (side 2 slot 2), P3 (slot 2) duels P2 (slot 1), while all four stand
    want = {"P1 vs P4", "P3 vs P2"}
    checked, broken = 0, []
    for ln in clash:
        m = re.search(r" CLASH duels (\w+) t (\d+): (.*)$", ln)
        if not m:
            continue
        if m.group(1) == "fall":
            break  # someone is down: from here the survivors gang up
        checked += 1
        got = {x.strip() for x in m.group(3).split(",")}
        if got != want:
            broken.append(f"{m.group(1)} t {m.group(2)}: {m.group(3)}")
    r["pair_duels_checked"] = checked
    if checked == 0:
        fail("no duel line with all four standing was logged")
    if broken:
        fail("the set pairs did not hold: " + "; ".join(broken[:3]))
    if not rel_line or "round over" not in rel_line[-1]:
        fail("the director did not hold the fight to the round's end")
    if any(" CLASH ERROR " in ln for ln in clash):
        fail("director error: " + next(ln for ln in clash if " CLASH ERROR " in ln)[20:300])
    if r["winner_side"] not in (1, 2):
        fail(f"no winner from the pick launch ({r['winner_side']!r})")
    r["sheet"] = contact_sheet(shots, "pick-flow-2v2", log)
    return r


def show(size, seed, rounds=1, framerate=60):
    """One seeded lore-team fight to watch: normal window, sound on, normal speed."""
    name = "clash-show"
    case = {"name": "show", "auto": {"size": size, "seed": seed}}
    module = loader(name, case)
    log = f"woo/logs/{name}.log"
    (ROOT / log).unlink(missing_ok=True)
    args = [sys.executable, str(TOOLS / "run_match.py"), "--p1", "chars_fix/Naruto/Naruto.def", "--p2", "chars_fix/Itachi/Itachi.def",
            "--rounds", str(rounds), "--time", "99", "--timeout", "1500", "--box", name, "--log", log, "--module", module,
            "--clash", "--seed", str(seed), "--visible", "--framerate", str(framerate)]
    print(f"launching a {size}v{size} lore-team Clash Watch (seed {seed}) in a normal window with sound ...")
    sys.stdout.flush()
    child = subprocess.run(args, capture_output=True, text=True, cwd=ROOT, encoding="utf-8", errors="replace", check=False)
    logtext = (ROOT / log).read_text(encoding="utf-8", errors="replace") if (ROOT / log).exists() else ""
    for ln in logtext.splitlines():
        if re.search(r" CLASH (launch|fighter|resonance|rivals|release|ERROR) ", ln):
            print("  " + ln.split(" CLASH ", 1)[1][:220])
    res = [ln for ln in child.stdout.splitlines() if ln.startswith(PREFIX)]
    print(res[0] if res else "no match result: " + " | ".join(child.stdout.splitlines()[-4:])[:400])
    return child.returncode


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--quick", action="store_true")
    ap.add_argument("--teams", action="store_true")
    ap.add_argument("--menu", action="store_true")
    ap.add_argument("--menu-full", action="store_true", help="--menu with the whole roster loaded (slow boot)")
    ap.add_argument("--menu-flow", action="store_true", help="launch CLASH WATCH 6V6 from the menu and play it out")
    ap.add_argument("--pick-flow", action="store_true", help="CLASH WATCH PICK 2v2 with a scripted setup screen, played out")
    ap.add_argument("--select-flow", action="store_true", help="CLASH WATCH PICK through the real select screen (6v3), played out")
    ap.add_argument("--fault", action="store_true", help="6v6 with a fighter held down and an injected error")
    ap.add_argument("--live", action="store_true", help="BATTLE: LIVE 2v2, 4v4 and 6v6, everyone at once")
    ap.add_argument("--shots", action="store_true", help="frames and a contact sheet per team/fault run")
    ap.add_argument("--show", action="store_true", help="watch one seeded lore-team fight (window and sound)")
    ap.add_argument("--size", type=int, default=6, help="--show team size (1-6)")
    ap.add_argument("--rounds", type=int, default=1, help="--show rounds")
    ap.add_argument("--framerate", type=int, default=60, help="--show render frame rate (the player config may use 144-280)")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--jobs", type=int, default=2)
    ap.add_argument("--seed", type=int, default=3)
    ap.add_argument("--timeout", type=int, default=900, help="per match, seconds")
    a = ap.parse_args()
    BOX.mkdir(parents=True, exist_ok=True)
    if a.show:
        sys.exit(show(max(1, min(6, a.size)), a.seed, max(1, a.rounds), a.framerate))
    if not (a.quick or a.teams or a.fault or a.live or a.menu or a.menu_full or a.menu_flow or a.pick_flow or a.select_flow):
        ap.error("pick --quick, --teams, --fault, --live, --menu, --menu-flow, --pick-flow, --select-flow, --menu-full or --show")
    turns = [dict(c, battle=c.get("battle", "turns")) for c in (QUICK if a.quick else []) + (TEAMS if a.teams else [])
             + ([FAULT] if a.fault else [])]
    cases = turns + (LIVE if a.live else [])
    if a.shots:
        cases = [dict(c, shots=40) if (c.get("teams") or c.get("tmode")) else c for c in cases]
    flag = has_clash_flag()
    results = []
    with ThreadPoolExecutor(max_workers=max(1, min(2, a.jobs))) as pool:  # never more than 2 engines
        futs = [pool.submit(run_case, c, a.seed + i, flag, a.timeout) for i, c in enumerate(cases)]
        for f in futs:
            r = f.result()
            results.append(r)
            if not a.json:
                status = "ok" if not r["failures"] else "FAIL"
                print(f"{status:4} {r['name']}: winner side {r.get('winner_side')}, {r.get('round_s_at_60fps', '?')} s round, "
                      f"{r.get('scenes', '?')} scenes, watchdog {r.get('watchdog', '?')}, director "
                      f"{r.get('director_ms_avg', '?')} ms avg / {r.get('director_ms_max', '?')} ms max, seen {r.get('seen')}"
                      + (f", sheet {r['sheet']}" if r.get("sheet") else ""))
                for x in r["failures"]:
                    print("     -", x)
    if a.teams:
        seen = set()
        for r in results:
            if r["fighters"] > 2 and not r["name"].endswith("fault") and not r["name"].startswith("live-"):
                seen.update(r.get("seen", []))
        for want in TEAM_EXPECT:
            if want not in seen:
                results.append({"name": "teams-total", "failures": [f"no '{want}' in any team match"]})
    menus = ((False, False, False, False, a.menu), (True, False, False, False, a.menu_full), (False, True, False, False, a.menu_flow),
             (False, False, True, False, a.pick_flow), (False, False, False, True, a.select_flow))
    for full, flow, pick, select in [(f, fl, pk, se) for f, fl, pk, se, on in menus if on]:
        r = run_menu(max(a.timeout, 1500) if (full or flow or pick or select) else min(a.timeout, 300), full, flow, pick, select)
        flow = flow or pick or select
        results.append(r)
        if not a.json:
            extra = (f", winner {r.get('winner_side')}, {r.get('release')}" if flow else "")
            print(("ok  " if not r["failures"] else "FAIL") + f" {r['name']}: shots " + json.dumps(r["shots"]) + extra
                  + (f", sheet {r.get('sheet')}" if r.get("sheet") else ""))
            for x in r["failures"]:
                print("     -", x)
    failures = [f"{r['name']}: {x}" for r in results for x in r["failures"]]
    if a.json:
        print(json.dumps({"results": results, "failures": failures, "clash_flag": flag}, indent=1))
    elif failures:
        print(f"{len(failures)} failure(s)")
    else:
        print("clash check passed")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
