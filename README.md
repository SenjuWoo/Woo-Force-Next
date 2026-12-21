<div align="center">

![Woo Force Next: a magenta crosshair mark beside the tagline 'An AI brain for Ikemen GO that makes AI-vs-AI anime fights worth watching', marked BETA 0.11.0-beta.2, with the chips 6 power tiers, 8 personas, finisher discipline and 996 fighters](docs/presentation/hero.png)

<img src="https://img.shields.io/badge/status-BETA-e23d2b?labelColor=140b07" alt="Status: BETA">
<img src="https://img.shields.io/badge/version-0.11.0--beta.2-ff7a18?labelColor=140b07" alt="Source version 0.11.0-beta.2">
<img src="https://img.shields.io/badge/roster-996%20characters-53d7ff?labelColor=140b07" alt="996 characters">
<img src="https://img.shields.io/badge/engine-Ikemen%20GO%20v1.0.0-8f9aa6?labelColor=140b07" alt="Ikemen GO v1.0.0">
<img src="https://img.shields.io/badge/platform-Windows-8f9aa6?labelColor=140b07" alt="Windows">
<a href="LICENSE"><img src="https://img.shields.io/badge/code%20license-MIT-3fb950?labelColor=140b07" alt="MIT license for the code"></a>
<a href="https://github.com/SenjuWoo/Woo-Force-Next/actions/workflows/ci.yml"><img src="https://github.com/SenjuWoo/Woo-Force-Next/actions/workflows/ci.yml/badge.svg" alt="CI"></a>

**[Download](#download-the-game-beta)** · **[What you get](#what-you-get)** · **[Tools](#tools)** · **[How it works](#how-it-works)** · **[Testing](docs/TESTING.md)** · **[Known issues](docs/KNOWN-ISSUES.md)** · **[Changelog](CHANGELOG.md)**

</div>

> [!WARNING]
> **This is BETA software. The current brain and tools are 0.11.0-beta.2, installed over the 0.9.0-beta.1 full-game download.** It is unfinished and has known bugs.
> Fights, balance and file formats will change between betas without notice. The roster is a first cut (see below).
> Please read [what BETA means here](#beta-what-that-means-here) before you try it, and report what you see.

Woo Force Next is **a playable anime fighting game on Ikemen GO, with an AI brain that makes AI-vs-AI fights worth watching.** It is an
Ikemen GO remake of a very large MUGEN roster (Woo Force). The game download bundles the engine, a screenpack, the characters and stages.
This repository holds the original work on top of that: the **AI brain** (Lua + ZSS mod), the **roster knowledge** it reads (power tiers,
personas, lore, canon partners and rivals) and the **tools** used to build, check and test it.

The goals: every character fights as itself, strong ones win but weak ones can come back, fighters from the same universe know each
other, canon partners team up, and nothing looks broken.

![Naruto and Luffy fighting in a native beta.2 AI-versus-AI regression match, with the stage, HUD and brain overlay visible.](docs/images/beta2-combat.png)

*Actual normal-speed combat capture from the beta.2 verification run. Character and stage artwork belongs to its respective authors.*

## What you get

- **Clash Watch, up to 6 against 6.** A cinematic watch mode. LIVE (default): everyone fights at once in duels across the stage, partners
  switch, and the camera follows the hottest fight with K.O., super, CLASH! and FATED CLASH highlights. TURNS: two lore-matched teams hold formation, fighters dash in, skills meet in
  multi-beat clashes with freezes, sparks and rolling power numbers, and the winner's real move lands. Canon partners jump in with
  follow-ups, rivals find each other for a FATED CLASH, a team from one series or faction fights with resonance, and the mode draws
  its own twelve-fighter HUD. One press on **CLASH WATCH 6V6** in the main menu starts one; **CLASH WATCH PICK** lets you choose the
  fighters and fills the rest of each side with their canon allies. Details: [docs/CLASH.md](docs/CLASH.md).
- **Six power tiers** set how fast a fighter reacts, how well it decides, its AI level and its attack and defence multipliers
  (0.86-1.20 and 0.90-1.15: lore order holds, the gap is narrower than in 0.9).
- **Eight personas** (effortless, tactician, zoner, rushdown, warrior, berserker, trickster, brawler) decide spacing, aggression, guarding,
  jumping, projectile and meter habits.
- **Three modes per fighter.** *Overmind* (the default) keeps the character's own AI and adds a decision layer on top; *pilot* drives
  characters that have no AI at all through a virtual controller; *coach* only sets the AI level and power scaling (forced, for A/B tests).
- **Finisher discipline.** Supers wait until the enemy is hurt, the bigger the move the longer it waits. A super that starts too early is
  cancelled, and the brain learns per-character ceilings.
- **Comebacks.** A *second wind* buffs the underdog after a lost round; *fighting spirit* gives a one-time swing at 25% life.
- **Morale.** Every fighter has a state of mind that moves with the fight: landing hits and knock-outs fire it up, taking damage and
  losing a teammate rattle it. A berserker is fed by pain, the proud shrug a setback off, the loyal take a fallen partner hard. It
  changes how they play (reaction, aggression, guarding), never how hard they hit.
- **Familiarity, learning and a record.** Strangers scout each other's moves; fighters adapt between rounds; and the game remembers
  who beat whom, so old opponents know each other, talk about it and hold grudges.
- **Team play and resonance.** Canon partners relay combos, rescue each other and open supers together. A team that belongs together
  (canon partners, one faction, one series) gets up to 8% attack and defence, and says so.
- **One error costs one round.** If the brain hits a bug it hands the fighters back to their own AI and comes back next round.
- **Watch-mode stall breaker.** A round that stops making progress ends as a time over after 2 minutes.
- **Live controls.** `F7` cycles the brain overlay, `F8` switches the brain on and off, `-woo off` starts a match without it.

![Four frames of one 6-against-6 Clash Watch fight: the PERFECT RESONANCE banner over both teams in formation with the twelve-fighter HUD, a clash at the contact point, a canon partner's FOLLOW-UP banner, and a clash beat with the power numbers 15 and 4](docs/images/clash-6v6.jpg)

*Clash Watch, 6 against 6: frames from a `clash_check.py --teams --shots` run on the game install. Character and stage artwork belongs to its respective authors.*

![Terminal: finisher_check.py plays four random 1v1 matches in Ikemen GO with the brain (Isshiki vs Okumura Rin, EGX-Daishinkan vs Nightmare Luffy, Star Platinum vs Gohan, Bardock vs Bertholdt), logs 13 supers by enemy life share, 4 supers cancelled at entry with their learned ceilings, and 0 violations](docs/presentation/screenshot-finisher.png)

![The Watch mode select screen of the download: the full 996-character grid with Naruto's portrait on the left](docs/images/select-screen.png)

*The real select screen in Watch mode, captured by `woo/tools/select_shot.py` from the restored game install.*

## Download the game (BETA)

The [0.11.0-beta.2 upgrade](../../releases/tag/v0.11.0-beta.2) carries Clash Watch, morale, team resonance and the record between fighters, and carries every 0.9.0-beta.2 fix. It contains the brain, the Clash Watch modules, the bridge and the complete Python toolkit; it preserves player settings, character profiles and learned data. A current source checkout already includes it. See [CHANGELOG.md](CHANGELOG.md).

The playable game is a **pre-release** made of 23 ZIP parts (39.7 GiB to download, about 58 GiB once extracted): **[download 0.9.0-beta.1](../../releases/tag/v0.9.0-beta.1)**.

1. Make an empty folder (not inside Program Files).
2. Download **every** `Woo-Force-Next-Game-0.9.0-beta.1-partNN.zip` and extract them all into that folder, in any order, merging folders.
3. Optional: check the files against `SHA256SUMS.txt`.
4. Download `Woo-Force-Next-Upgrade-0.11.0-beta.2.zip` from the [0.11.0-beta.2 release](../../releases/tag/v0.11.0-beta.2). Close the game, back up your existing brain/bridge/tool files, then extract the upgrade into the same game folder and replace those files. Do not extract it into a second nested folder. Verify its checksum against that release's `SHA256SUMS.txt`.
5. Run `Ikemen_GO.exe` and pick **Watch mode** (AI vs AI), **Clash Watch** (the cinematic mode), or any other mode. The brain log should identify `0.11.0-beta.2`.

Already have the full beta.1 game? Download only the upgrade. It contains no characters, engine, saves, configuration, roster profiles or learned data. The development tools optionally need Python and `pip install -r woo/tools/requirements.txt` (in a source checkout the same file is `requirements.txt` at the root); playing needs no Python. To recover only the missing batch CSV from existing profiles, run `python woo/tools/roster_analyzer.py --summary-only`.

Needs Windows 10/11 64-bit, a GPU with OpenGL 3.3, and about 60 GiB of free disk. It starts full screen at 1920x1080 with MSAA 4; change that in `save/config.ini`.

**What is in this beta's roster:** 996 anime characters, the original Jump Force-style set (Dragon Ball, Naruto, One Piece, Bleach, JoJo,
One Punch Man, Saint Seiya, Fairy Tail, My Hero Academia and more; the list with each character's author is
[docs/ROSTER.tsv](docs/ROSTER.tsv)). **Not included for now:** the custom additions made after that set (non-anime, original and adult characters).

### Already have an Ikemen GO install?

You can add just the brain to it: `Woo-Force-Next-Brain-0.9.0-beta.1.zip` from the beta.1 release, then the 0.11.0-beta.2 upgrade ZIP over it
(the brain kit alone is the 0.9 brain, without Clash Watch), or the files in this repository. Manual, Windows,
and untested outside the author's setup: [docs/INSTALL.md](docs/INSTALL.md).

The brain writes `woo/logs/brain.log` (version at start, one summary per round, every cancelled or held super, and any error).

## BETA: what that means here

- **Unfinished.** Behaviour, balance and data formats change between betas. A 0.9.x release can break your settings or generated data.
- **One machine.** Built and tested on Windows 11 with Ikemen GO v1.0.0. Other systems and other engine versions are untested.
- **Automated tests only so far.** The numbers below come from headless AI-vs-AI matches at 4x speed. A human play-test of this exact build
  in Watch mode is still pending.
- **Known problems exist.** See [docs/KNOWN-ISSUES.md](docs/KNOWN-ISSUES.md). Some characters stall, deadlock or look odd; a few are
  character bugs the brain cannot fix. The characters are community-made and vary in quality.
- **First-cut roster.** Only the 996 characters above are in; more will follow once they have been checked.

## Tools

The tools in `woo/tools/` expect the **full install layout** (engine, roster, generated profiles), so they are developer tools, not
something that runs from a bare clone. Python 3.14 with Pillow 13 and NumPy 2: `python -m venv .venv`, then
`.venv/Scripts/python -m pip install -r requirements.txt -r requirements-ci.txt` (`requirements-ci.txt` adds the linter).

| Need | Command |
|---|---|
| One test match with the brain, in a throw-away sandbox | `python woo/tools/run_match.py --p1 <a.def> --p2 <b.def> [--rounds N] [--speed N] [--woo off]` |
| Supers only start when the enemy is hurt | `python woo/tools/finisher_check.py --n 14` (`--team 2 --n 8` for 2v2) |
| How often Watch-mode rounds stall | `python woo/tools/stall_ab.py --n 20 --seed 11 --modes on` |
| Clash Watch on the real engine: duels, 2v2, 4v4, 6v6, live battles, the menu entries, the PICK select screen, error recovery | `python woo/tools/clash_check.py --quick` (`--teams`, `--live`, `--menu`, `--menu-flow`, `--pick-flow`, `--select-flow`, `--fault`; `--shots` saves a contact sheet) |
| Watch a Clash Watch fight in a normal window with sound | `python woo/tools/clash_check.py --show --size 6 [--seed N]` |
| Who beats whom across power tiers (round win rate by tier gap, Elo) | `python woo/tools/ladder.py --matches 60 --jobs 5` |
| Brain against each character's own AI | `python woo/tools/ab_test.py` |
| What the identity layer did in a batch | `python woo/tools/identity_check.py` |
| Roster tiers, personas and profiles | `python woo/tools/roster_analyzer.py` (`--summary-only` rebuilds only the batch CSV; `--only <folder or def>` registers one character and merges its row; failures go to `woo/roster/summary_failed.csv`) |
| Wire an install to the content and rebuild `data/select.def` | `python woo/tools/setup_ikemen.py` (refuses to overwrite a select.def changed since its last write unless `--force`) |
| Select-screen cache overlays, portrait and fight sizes | `python woo/tools/char_cache.py --measure` (`size_scan.py` is the older, superseded size report) |
| Overlay colours against the original, all palette slots of one character | `overlay_compare.py`, `pal_sheet.py` |
| English startup splash | `python woo/tools/logo_en.py` |
| Per-character identity (style, roles, lore traits) used by the brain | `woo/tools/identity.py` (run it alone for its self-check); shared helpers are in `woolib.py` |
| Roster health: load crashes, silhouettes, junk palettes | `crash_scan.py`, `health_scan.py`, `health_run.py`, `color_scan.py`, `pal_scan.py`, `pal_judge.py` |
| Character fixes that leave the originals untouched | `cns_fix.py`, `act_orient.py`, `sff1_fix.py`, `sff2_portrait_fix.py`, `font_rgba.py` |
| Select screen order and a real screenshot of it | `select_order.py`, `select_shot.py` |
| Build the game download / the beta upgrade | `make_game_pack.py`, `make_upgrade_pack.py` |
| The game will not start, or stops while loading the roster: which listed character is missing a file | `python woo/tools/install_check.py` (static, about a second for 996 characters; the gate runs it on a game install) |
| Every check that needs no game: compileall, ruff, unit tests, self-checks, Lua syntax and tests (CI runs the same) | `python woo/tools/gate.py` (`--quick` skips the unit tests and Lua test runs) |
| Repository and tool regressions only | `python -m unittest discover -s tests -v` |

![Terminal: run_match.py plays Naruto against Luffy for two rounds with the time-over fixture; it prints TIMEOUT REGRESSION PASS losses=1 wind=0.425, match exit 0 after 35 s and MATCH_RESULT rounds [2, 2]; the brain log shows woo_brain 0.9.0-beta.2 loaded and both rounds starting in overmind mode with tier and persona](docs/presentation/screenshot-timeout-regression.png)

## How it works

- `external/mods/woo_brain.lua` - the brain: a Lua mod hooked into Ikemen GO's loop. It reads the roster knowledge, picks the mode per
  fighter, gates supers, adapts between rounds and writes `woo/logs/brain.log`.
- `data/woo_brain.zss` - the input and power-scaling bridge the brain drives fighters through.
- `external/mods/woo_clash.lua`, `woo_clash_rules.lua`, `woo_clash_show.lua`, `woo_clash_live.lua` - Clash Watch: the director, its rules
  (pure Lua), its overlay and the live battlefield. In a live battle the brain pilots and the director directs; in TURNS the brain stands down. [docs/CLASH.md](docs/CLASH.md).
- `woo/profiles.ini`, `lore.txt`, `lore_extra.txt`, `duos.txt`, `series.txt` - tiers, personas, lore, canon partners and rivals.
- `patches/` - one small fix for stock Ikemen GO v1.0.0 (CI checks that it applies).

Details: [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md).

### What is where

| In this repository (MIT, the code) | In the release download (not in git) | Not available |
|---|---|---|
| `external/mods/woo_brain.lua`, the brain | The whole game, ready to run: Ikemen GO v1.0.0 (MIT), the screenpack, 996 characters, stages, sounds | The custom, non-anime and adult characters |
| `external/mods/woo_clash*.lua`, Clash Watch; `data/woo_brain.zss`, the input and power-scaling bridge | `Woo-Force-Next-Brain-0.9.0-beta.1.zip`: only the brain, knowledge files and analyzer, for people who already have an Ikemen GO install | |
| `woo/profiles.ini`, `lore.txt`, `lore_extra.txt`, `duos.txt`, `series.txt` (tiers, personas, lore, partners) | | |
| `woo/tools/`: analyzer, game-pack builder, test harness, health and palette tools | | |
| `docs/ROSTER.tsv`: the roster with each character's author | | |
| `patches/`: one small fix for stock Ikemen GO v1.0.0 | | |

## How well does it work?

The figures below are historical beta.1 reports. Its balance tools compared raw remaining health and could miss failed samples; treat tier/comeback percentages as provisional until rerun with the corrected beta.2 outcome checks. Current source regression commands are in [docs/TESTING.md](docs/TESTING.md).

Automated results, headless AI-vs-AI at 4x speed, 2026-10-22, brain 0.9.0-beta.1, measured on the author's full 1,637-character
development roster (the 996-character download is a subset of it). These measure the brain against its own goals; they are not a claim
about how it feels to watch.

| Check | Result |
|---|---|
| Supers starting before the enemy is hurt, 1v1 | **0 of 110** |
| Supers starting before the enemy is hurt, 2v2 | **0 of 124** |
| 1-round matches that stalled (20 matches) | **1 of 20** (a character deadlock that also happens with the brain off) |
| Higher tier wins a round, tier gap 1 / 2 / 3 / 4 | 36% / 85% / 79% / 100% |
| Underdog that lost round 1 takes round 2 | about 19-21%, and wins the match about 4 times in 37 |
| Brain cost | 0.41 ms per tick on average, 4.7 ms worst fight tick (2v2, 1x speed) |
| The download itself | 23 parts hash-checked, extracted copy boots with all 996 characters and plays AI-vs-AI matches with the brain; nobody has hand-played it yet |

How these were measured, and what they do not cover: [docs/TESTING.md](docs/TESTING.md).

## Reporting problems

Use the [bug report form](../../issues/new/choose) and attach the relevant part of `woo/logs/brain.log`. Security reports: see [SECURITY.md](SECURITY.md).

## Credits, licensing and takedowns

- **Ikemen GO** is MIT-licensed, by the [Ikemen GO contributors](https://github.com/ikemen-engine/Ikemen-GO). This project is a mod for it and is not affiliated with it.
- **Characters, stages, sounds and the screenpack** in the download were made by many community authors, who keep their rights; each
  character's author tag, taken from its own files, is in [docs/ROSTER.tsv](docs/ROSTER.tsv). The characters portrayed belong to their
  respective rights holders; this project is not affiliated with or endorsed by any of them.
- The original code and data files in this repository are under the [MIT license](LICENSE). That license does **not** cover the
  characters, stages, sounds or screenpack. `patches/` modifies an MIT-licensed Ikemen GO file and is offered under the same terms.
- **If you made or own something in the download and want it credited differently or removed,** open an issue here and it will be dealt with promptly.
- By SenjuWoo.

See [CHANGELOG.md](CHANGELOG.md) for every release.
