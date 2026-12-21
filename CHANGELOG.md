# Changelog

All notable changes to Woo Force Next. Format follows [Keep a Changelog](https://keepachangelog.com/); versions follow [Semantic Versioning](https://semver.org/)
with `-beta.N` pre-releases. While the project is BETA (0.x), any release may change behaviour, balance and file formats.

## [Unreleased]

## [0.11.0-beta.2] - 2026-12-20

Upgrade release for the 0.9.0-beta.1 full game (install it over 0.11.0-beta.1, any 0.10.0 beta, 0.9.0-beta.2 or beta.1).
CLASH WATCH PICK picks teams of any size up to 6 without asking for a team mode, and its setup screen starts the fight as
set.

### Fixed
- **Clash Watch PICK fell back to TURNS when you pressed confirm.** The setup screen opens on the BATTLE row, and the
  confirm button there switched LIVE to TURNS instead of starting, so the fight played as staged turns. Confirm (or back)
  now starts the fight from any row; left/right change a row.
- **Clash Watch PICK asked for a team mode before the picks** (SINGLE, SIMUL, TURNS, TAG), then again on the setup
  screen, and SIMUL stopped at 4 a side. The select screen now asks only TEAM SIZE: one SIZE item, left/right from 1 to
  6 for each side (side 2 is asked after side 1 has picked). LIVE or TURNS is the setup screen's BATTLE row.

### Added
- `clash_check.py --select-flow`: CLASH WATCH PICK through the real select screen, driven by the screen's own keys: the
  team menu offers only SIZE, side 1 presses + until it stops at 6, side 2 takes 3, nine fighters are picked, one
  confirm on the setup screen starts a LIVE 6v3 battle that is played to its result.

## [0.11.0-beta.1] - 2026-12-19

Upgrade release for the 0.9.0-beta.1 full game (install it over beta.1, beta.2 or any 0.10.0 beta). Clash Watch becomes a
live battle: everyone fights at the same time, the camera follows the best fight.

### Added
- **BATTLE: LIVE (the new default).** Every fighter fights for real at the same time, piloted by the Woo brain (players 1-8)
  or the engine AI (attached players 9-12); nobody stands waiting for a turn. The director pairs the fighters into duels by
  the MATCHUPS setting (a lone fighter of the smaller side takes on two or three), spreads the duels across the stage and
  lets each fighter be hit only by its current duel foes, so a battle reads as several fights instead of one pile.
  MIX-UP swaps the partners of two calm duels every 10-16 s, ROTATE shifts every duel one place every 15 s, SET PAIRS
  keeps your pairs, BY STYLE puts canon rivals together. When a fighter falls its foes join another duel.
- **Dynamic camera.** Every duel builds heat from damage dealt, combos, supers, low life and canon rivals. The camera
  zooms on the hottest duel, frames two when both are hot, holds each shot at least 2 s and pulls wide when the battle
  goes quiet. The focused duel's fighters are marked on the team HUD.
- **Live highlights.** K.O. (flash, freeze, shake, call-out), big hits (12% of life or more), supers (banner on the
  focused duel, call-out elsewhere), trades (CLASH!, rare), the first exchange of canon rivals (FATED CLASH banner), partner
  switches (VS tags), GUARD BREAK! (four blocked hits within 5 s leave the fighter unable to guard for 1.5 s) and the team
  resonance and rivals banners at the start.
- **Battle pace and sudden death.** Real engine damage, multiplied by a pace that grows with team size (x1.6 at 2 a side up
  to x2.8 at 6, since a crowd lands fewer hits) and, from 60 s on, by 25% more every 20 s (SUDDEN DEATH). A measured 6v6
  (Team 7 and friends against the Akatsuki) now ends in about 2 minutes 15 s with ten real K.O.s.
- **Engage rush.** A fighter left standing idle far from its duel foe dashes in (afterimage, passing through the others).
- **BATTLE row on the setup screen:** LIVE or TURNS (the staged turn-based clashes of earlier versions, unchanged).
- `clash_check.py --live`: a 2v2 (two rounds), a 4v4 and a 6v6 played live: duels, partner switches, real knock-outs (an attached
  fighter in the 6v6), a winner and the director's cost per tick. `--pick-flow` and `--menu-flow` run live;
  `--quick`, `--teams` and `--fault` run TURNS.

### Changed
- The brain's own-AI fighters (OWN AI mode) and the engine's auto-turn go for the nearest enemy. In a live battle, while
  another enemy stands nearer than the fighter's duel foe, the brain walks it past (no push while it passes) to its foe.
- The brain's debug overlay stays off while a live battle runs, and its stall breaker (forced time over after two quiet
  minutes) stands aside: the live director owns the end (round timer frozen for 4 minutes, sudden death).
- The setup screen packs its rows tighter when six pairs are listed.

## [0.10.0-beta.3] - 2026-12-19

Upgrade release for the 0.9.0-beta.1 full game (install it over beta.1, beta.2, 0.10.0-beta.1 or 0.10.0-beta.2). Clash Watch
PICK fields exactly the fighters you pick, and a new setup screen lets you orchestrate the match: who faces who, mix-ups and
the lineup.

### Fixed
- **CLASH WATCH PICK added fighters you did not pick.** A 2 vs 2 pick was filled up to 6 a side with lore matches. PICK now
  fields exactly the fighters picked; filling short sides is an option on the setup screen (TEAMS: FILL TO 6).
- **README cover and social preview showed 0.10.0-beta.1.** They show the current version.

### Added
- **Clash Watch setup screen** after PICK's select screen: TEAMS (as picked, or fill to 6), MATCHUPS, LINEUP and, for set
  pairs, who faces who (each fighter of side 1 against a fighter of side 2 you choose). Up/down chooses, left/right changes,
  START (or back) starts the fight. The choice is kept for the session and the one-press CLASH WATCH 6V6 uses it too.
- **Matchups.** MIX-UP (default): every turn each fighter goes for a fresh foe, the one it has faced least, not last turn's,
  and not one already swarmed, so a 2 vs 2 is no longer the same two duels. ROTATE: the pairs shift one place every turn.
  SET PAIRS: your pairs hold every turn while both stand; a fighter whose foe is down, or who has no pair, mixes it up.
  BY STYLE: the earlier behaviour (canon rivals first, then each persona's own aim).
- **Lineup.** BY ROLE (the tactical formation) or AS PICKED: first pick nearest the centre, in pick order, whatever the fight
  does.
- **Up to 6 a side on PICK's select screen** with the TURNS team mode (SIMUL stays at the engine's 4 a side).
- `clash_check.py --pick-flow`: arms CLASH WATCH PICK, hands launchFight a 2 vs 2 pick, plays a scripted setup screen and the
  fight, and checks the 2v2 is exact and the set pairs hold every turn. Test aids `WOO_CLASH_SETUP`, `WOO_CLASH_SETUP_KEYS`
  and `WOO_CLASH_SETUP_SHOTS`.

## [0.10.0-beta.2] - 2026-12-19

Upgrade release for the 0.9.0-beta.1 full game (install it over beta.1, beta.2 or 0.10.0-beta.1). Clash Watch fixes: no flicker,
no grey band after round 1, no fighters stuck inside each other, and a fight that moves like a battle.

### Fixed
- **Clash Watch overlay flickered** on monitors running the game above 60 frames a second. The engine runs Lua at 60 logic
  ticks a second and clears the overlay after every drawn frame, so at `Framerate = 280` the HUD, captions and letterbox showed
  on about one frame in five. While the director owns a fight it now renders at the logic rate (in memory, never saved) and
  gives the player's frame rate back on pause and at the round end.
- **Grey or white band over the screen from round 2.** The screen-flash timer kept round 1's clock after the overlay clock
  restarted, so the flash was drawn at an alpha far past full until the new round caught up. The clock resets every round and
  a flash from an earlier round is never drawn.
- **Dark band at the bottom of zoomed shots.** The camera framing assumed a zoom about the screen centre; the engine zooms about
  the ground line. Shots now put the fighters' feet at 78% of the screen height and never show the area under the stage floor.
- **Fighters clipping into each other after a clash.** A dash now ends with a hard stop instead of sliding on its momentum,
  spacing corrections slide over a few ticks instead of jumping, and a fighter left standing in an enemy's space eases back to
  its own side.
- **Fighters running into each other and freezing in place.** The director's Lua state changes into common states (run, idle,
  hop back, guard) did nothing for characters that inherit those states, and a fighter it put back to idle had no control, so
  most walks and runs never started: fighters stood still or slid in their stance, jammed in crowds and shoved each other.
  Common states now go through `selfState`, idle gives control back and a run takes it, a fighter on its way passes through
  the others instead of pushing, and a stalled move slides the right way (it used to push a fighter backing off forward).
- **Call-outs drifting off the fighters while the camera moved.** The overlay mirrored the engine's zoom easing backwards (18% a
  tick against the camera's 82%); both now ease 12% a tick.

### Changed
- **Tactical formation with an open arena.** Each turn a side lines up by role (rushdown and berserker in front, zoners and
  tacticians behind), pulls hurt, staggered and panicking fighters back, and presses forward or gives ground with the morale
  balance. Four or more a side form two ranks. The lines hold back from the centre, so every exchange plays in open space.
- **Fighters walk and run.** They walk short ways with their own walk animations and run long ones with their own runs, facing
  the way they go. The two fighters of an exchange step out of their lines to marks either side of the centre, then dash in
  and meet there; everyone else holds the line and watches. Scenes no longer wait for everyone to settle: the next scene opens
  while the last fighters go home, so the long pauses between exchanges are gone. Fighters recoil from a lost clash beat and
  shift their footing between scenes.
- **Smoother, clearer camera.** The camera eases in, out and along (12% a tick instead of 82%), frames everyone in the shot,
  and the name of each fighter in an exchange rides over its head. The wide turn shot shows target names only while six or
  fewer fighters stand, so a 6v6 turn card is no longer a wall of text.
- Speed dice and target names over the fighters follow them as they move; call-outs on one spot stack instead of printing over
  each other.
- Clash Watch director 0.3.0. `clash_check.py --show` takes `--rounds` and `--framerate`; `run_match.py` takes `--framerate`.
  New test aids: `WOO_CLASH_POSLOG` (positions and states every n ticks) and `WOO_CLASH_FILM` (a frame every n ticks).

## [0.10.0-beta.1] - 2026-12-04

Upgrade release for the 0.9.0-beta.1 full game (install it over beta.1 or beta.2). Adds Clash Watch, a mind for the brain (morale, team
resonance, a record between fighters), a sidecar file so a new character can describe itself, and fixes from an audit of every tool.

### Added
- **Clash Watch**, a cinematic AI-versus-AI watch mode for teams of up to **6 against 6**. A director stages the fight as scenes: both
  sides hold a two-rank formation, fighters dash in with afterimages, their skills meet in a multi-beat clash with impact freezes,
  zoom, sparks, shake and rolling power numbers, the loser of a beat loses a coin, and the winner's real move lands. Speed is rolled
  every turn, fighters stagger at life thresholds, morale swings and can panic, and a killing blow freezes the screen under a K.O.
  call-out. The mode draws its own team HUD (twelve life bars, turn order, skill captions) in place of the engine's.
  See [docs/CLASH.md](docs/CLASH.md), which labels every rule as read from the reference game's data or designed for this mode.
- **Two menu entries next to WATCH.** CLASH WATCH 6V6 starts a fight between two lore-matched teams of six with one press (a canon set
  against its rivals, different every time, close in tier, and nobody fights against their own group). CLASH WATCH PICK opens the
  select screen: pick anyone, a side with fewer than six is filled with canon partners first, then the lore group, then the series;
  two single fighters stay a duel. `-woo.clash 1` turns the director on from the command line.
- **Six a side on the stock engine.** Ikemen GO fields four fighters a side; fighters five and six ride the stage's attached-character
  slots and are put on their team by the bridge. Nothing in `stages/` is written.
- **Follow-ups and assists in Clash Watch.** After a won clash a canon partner dashes in under its own banner with a follow-up strike;
  a teammate from the same lore group or series may assist. Canon rivals on opposite sides seek each other out for a FATED CLASH.
- **Team resonance.** A team that belongs together fights better: canon partners, one faction, one series. In Clash Watch it is a
  banner in the opening and a bonus to coin tosses and speed; in every other mode the brain gives up to 8% attack and defence
  (3% a canon partner, 2% a shared faction, 1% the same series, 2% more for a full set) and calls it out.
- **Morale.** Every fighter has a state of mind from -1 to +1 that moves with the fight and with who they are: a berserker is fed by
  pain, the proud shrug setbacks off, the loyal take a fallen partner hard, the effortless barely move. It changes reaction time by up
  to 8% and, past the FIRED UP or RATTLED line, aggression, super appetite and guarding. It never changes damage.
- **A record between fighters** (`woo/roster/rivalry.tsv`, written at runtime). Fighters that have met know each other better, mention
  the record in their opening lines and hold a grudge when they are behind. `-woo.rivalry <file>|off`.
- **Character sidecar** (`woo.json` next to a `.def`, [docs/CHARACTER-SIDECAR.md](docs/CHARACTER-SIDECAR.md)): tier, persona, series, lore,
  lines and a Clash Watch kit for one character. `roster_analyzer.py --only <def>` registers it without touching the rest of the roster.
- `-woo.seed N` seeds the brain's (and the Clash Watch director's) random choices; `run_match.py` gains `--seed`, `--clash`,
  `--keep-rivalry` and `--expect-recovery`.
- `woo/tools/gate.py`: one command for every check that needs no game. CI runs the same command.
- `woo/tools/clash_check.py`: real-engine Clash Watch checks (`--quick`, `--teams` for 2v2, 4v4 and 6v6, `--menu`, `--menu-flow`,
  `--fault`), contact sheets of a run (`--shots`), and `--show [--size 6]` to watch one seeded lore-team fight in a normal window with sound.
- `woo/tools/install_check.py`: lists every character in `data/select.def` whose def names a file that is not there. One such
  file makes the engine stop while it loads the roster, before the menu. The gate runs it on a game install.

### Changed
- **Tier table narrowed**: attack 0.86-1.20 and defence 0.90-1.15 (were 0.80-1.30 and 0.85-1.25). On the fixed-seed 60-match ladder the
  higher tier won a round 59% / 92% / 100% at tier gap 1 / 2 / 3 before and 50% / 88% / 100% after; with 24-37 rounds per row that
  difference is within sampling noise, and gaps of three or more are decided by reaction and skill, not by these multipliers.
- A Lua error in the brain costs one round instead of the session: the fighters go back to their own AI with their banked power, the
  round result is still recorded, and the brain returns next round. Three errors in a match keep it off until the next match.
- The brain log is opened once per session instead of once per line (measured: about 4 microseconds a line against 123-359, and the
  worst single write 0.6 ms against 2-410 ms).
- The brain stands down for another controller (`woo_brain.director`) and resumes without rebuilding its fighters.
- `ladder.py` is resumable for real (`<out>.done` checkpoint, one retry per failed match, exit 1 with the failed matches listed), and
  refuses to append to a results file it cannot account for.
- Tools that hit a failure exit 1 instead of 0; `roster_analyzer.py --only` exits 2 on no match or more than one; `stall_ab.py` fails
  above `--max-stall` (default 10%); `char_cache.tsv` gains a `big_h` column.
- Python 3.14, Pillow 13 and NumPy 2 with pinned ranges; one shared helper module (`woolib.py`) replaces seven copies of the same parsers.

### Fixed
- `roster_analyzer.py --only` rewrote the roster index with only the matched rows (996 rows became 1) and matched by substring.
- Overlay writers produced CR CR LF line ends, `sff1_fix.py` overwrote existing overlays, `setup_ikemen.py` could wipe a sorted
  `select.def`, and `act_orient.py` / `pal_scan.py --only` truncated full reports.
- `select_order.py` crashed on a missing `char_cache.tsv` or rollback folder; batch scans aborted on the first crash;
  `health_run.py` kept a file lock on odd screenshots; `make_game_pack.py` shipped the live `save/config.ini`.
- `run_match.py` silently ignored config keys it could not find and crashed on non-cp1252 output; `identity_check.py` was not
  reproducible from its seed.
- The brain silently dropped CRLF lines of `gate_learned.tsv`.
- Docs that were not true (a ladder "comeback" statistic the tool never computed, flags and outputs that did not exist, the supported
  version), six author names in `docs/ROSTER.tsv`, and seven stray control bytes in a test.

### Distribution
- The upgrade pack ships every `external/mods/woo_*.lua` module (the brain and the three Clash Watch modules), the bridge, the tools and
  the Lua test fixtures.

### Documentation
- New: [docs/CLASH.md](docs/CLASH.md) (Clash Watch) and [docs/CHARACTER-SIDECAR.md](docs/CHARACTER-SIDECAR.md). TESTING.md says that test matches
  run muted and off-screen by design and names the commands that show one (`clash_check.py --show`, `run_match.py --visible`).
- README reorganised around a cover image and section links, with the BETA notice still on the first screen. New proof images from real runs on the game install: a four-match `finisher_check.py` run (0 violations), the two-round time-over regression with its brain log, and the Watch-mode select screen. A tools table lists every developer command. No brain, bridge, data or tool changed.
- README notes that a source checkout keeps the tool requirements in the root `requirements.txt` (the upgrade ZIP places it at `woo/tools/requirements.txt`).

## [0.9.0-beta.2] - 2026-10-30

Upgrade release for the 0.9.0-beta.1 full game. The upgrade ZIP contains the current brain, bridge and complete Python toolkit; it does not replace settings, generated profiles or learned data. The large full-game download remains the beta.1 base.

### Fixed
- Round outcomes use the engine's per-fighter win/loss/draw flags after hit resolution settles. Positive-life time-over losses now count for adaptation and next-round second wind; draws and KO members of winning teams are classified correctly.
- Match tools reject engine panic, timeout, incomplete results and empty samples. Batch scoring uses explicit engine outcomes rather than raw remaining health; finisher violations return a failing exit code.
- Test matches use isolated learned-gate data and optional Lua regression modules in their copied configs, preserving the player's settings and learned baseline.
- `roster_analyzer.py --summary-only` restores the batch roster CSV from existing selected profiles without regenerating or changing them.
- Added Lua outcome/adaptation/second-wind regressions to CI and Python failure-path/data-preservation regressions. Historical balance figures require a fresh baseline with the corrected reporters.

### Distribution
- Added a deterministic upgrade pack built from an exact Git commit, with per-file provenance and SHA-256 checksums. Install over the existing beta.1 game; no full-game redownload is needed.

## [0.9.0-beta.1] - 2026-10-22

First public BETA: the brain, the roster knowledge files and the tools, as a source repository. Not a finished product; see
[docs/KNOWN-ISSUES.md](docs/KNOWN-ISSUES.md).

### Added
- **The playable game** as a pre-release download: Ikemen GO v1.0.0, the screenpack, 996 anime characters (the original Jump Force-style set), stages, sounds and the brain, in ZIP parts under GitHub's 2 GiB file limit, with `SHA256SUMS.txt`. Not in git. Custom, non-anime and adult characters are not included yet.
- `docs/ROSTER.tsv`: the shipped roster with each character's author tag; `woo/tools/make_game_pack.py` builds the download from a project folder.
- The brain (`external/mods/woo_brain.lua`) and its input/power bridge (`data/woo_brain.zss`) for Ikemen GO v1.0.0: six power tiers, eight
  personas, overmind / pilot / coach modes, lore-driven partners and rivals, familiarity and between-round learning, team relays and unison supers.
- Finisher discipline: supers wait for a hurt enemy; early starts are cancelled and per-character ceilings are learned at runtime.
- Comeback systems: second wind (scaled by tier gap and by how badly the round was lost) and fighting spirit.
- Watch-mode stall breaker (2 minutes, less than 10% life lost in the last 60 s).
- The version is logged at start (`woo_brain 0.9.0-beta.1 (BETA) loaded`); `gate OPEN` log lines name the reason a gate opened.
- Tools under `woo/tools/`: roster analyzer, match runner, finisher / stall / ladder / A-B test harnesses, health, crash and palette scanners,
  `pal_judge.py` (judges palette candidates from the decoded sprites).
- `patches/start-lua-palette-default.patch`: stock Ikemen GO v1.0.0 picks a random palette for an AI fighter whose `pal.defaults` is blank; this uses the first free slot.
- CI (Lua syntax, Python lint, repository checks, patch check), Dependabot, issue form.

### Development notes: bugs the test harnesses found and fixed before this release
- A cancelled super left the fighter frozen in idle (control was not given back); rounds stalled for the full time.
- Supers that start with almost no meter were freed too eagerly and then fired at full enemy life; the free rule now needs a cancel loop.
- A 3-bar super could start under a 1-bar clamp: the clamp now takes the lowest learned ceiling of every shut level.
- The gate leaked a full meter in round-2 intros: it is now shut during every intro.
- Fighters that kept a charge state forever starved the round: the clamp releases during ctrl-less charging; Zoro's power charge exits again.
- 2+ bar finishers retried by the character's AI every few ticks fired early once freed: the brain now pilots that fighter until the gate opens.
- A fighter guarded forever against an enemy that sat in one charge state for seconds (Shadow V2 vs Gohan_Beast stalled 5 of 12 rounds, now 0 of 13).
- A nil hit ledger at the start of round 2 switched the brain off for the match.
- The comeback boost did not make comebacks more likely; it now scales with how badly the lost round was lost.
- `roster_analyzer.py`: a regex that could backtrack exponentially on odd command names (CodeQL `py/redos`) is now a linear tokenizer with identical results.

### Known limits
- Tuned and tested only on Windows 11 with Ikemen GO v1.0.0, with automated AI-vs-AI runs.
- The human play-test of this build is pending.

## Before 0.9.0-beta.1

Internal development from 2026-10-08 (not released).
