# Known issues (source 0.11.0-beta.1)

This is a BETA. These are the problems the author knows about; there will be others.

## Scope of this beta
- **First-cut roster.** The download holds 996 anime characters (the original Jump Force-style set, [docs/ROSTER.tsv](ROSTER.tsv)). The custom additions (non-anime, original and adult characters) are left out for now.
- **Community characters vary.** They were made by many authors over many years: a few crash, look wrong, have odd hitboxes or are badly balanced. The author's overlay fixes ship with the game; report anything else with the character's name.
- **Size.** About 58 GiB extracted, split into ZIP parts because a release file cannot exceed 2 GiB.

## The game stops while loading
- **Four characters keep their state files under a `.part` extension** (`CAP.part`, `HUB.part`, `SYS.part` in *Diavolo*,
  *Diavolo Requiem*, *Goku_Xeno_SS4* and *SS4 LB Goku*). A cleanup tool that deletes `*.part` as unfinished downloads removes them,
  and the engine then stops with `failed to preload ...` before the menu. `python woo/tools/install_check.py` names every missing
  file; restore them from the game download (parts 05, 09 and 17).

## Not yet verified
- **No human play-test of this build.** All evidence is automated AI-vs-AI at 4x speed (see [TESTING.md](TESTING.md)).
- **One machine.** Windows 11, Ikemen GO v1.0.0. Tiers, personas and lore were written for this roster.
- **Install steps are untested on a clean machine** ([INSTALL.md](INSTALL.md)).

## Fights that stall or look wrong
- **Brain-independent stalls.** Some characters deadlock or become unkillable by their own design; the brain cannot fix them (checked with `-woo off`).
  Examples: *platinum sperm vs Titan Colossal* (both transform at the start and one fighter sits in an untouchable state at 100 life);
  *Hakari Kinji*'s Jackpot (full power and full regeneration) outlasts a round. The stall breaker ends such a round as a time over after 2 minutes.
- **Clash Watch LIVE: CLASH! trades are rare.** The trade call-out needs both fighters of a duel to take a fresh hit
  within 20 ticks; AI fighters seldom trade, and none fired in the test battles (2v2 over three rounds, 4v4, 6v6).
  GUARD BREAK! fires now and then (seen in the 4v4).
- **Power-tier defence is inverted for MUGEN-format characters.** The brain multiplies each fighter's defence by its tier
  (0.90 at tier 1 up to 1.15 at tier 6, plus second wind and resonance) with `DefenceMulSet`. Ikemen applies that value as
  1/value for characters without an Ikemen version in their def (most of this roster), so a strong fighter takes slightly
  more damage instead of less; the attack side of the tier scaling works as meant. Found 2026-12-19; not changed yet
  because fixing it shifts Watch-mode balance and needs a new ladder. Clash Watch LIVE does not use it for its pace.
- **One-frame super flash.** A super that starts too early is cancelled on its first tick, but the character's own super pause has already begun.
  About 0.4 cancels per fighter per round in 2v2. Only an engine change would remove the flash; holding the AI instead would replace the character's
  own AI with the brain for long stretches, which costs more identity than it saves.
- **Early learning.** Per-character power ceilings are learned at runtime (`woo/roster/gate_learned.tsv`), so a character's first matches show more cancelled supers.
- **Supers missing from a character's parsed move list** are held back only by the power clamp, not by the cancel.
- **No profile, no brain.** A character without a generated profile fights with its own AI, unchanged.

## Balance
- **Balance needs a fresh baseline.** Earlier beta.1 tier and comeback percentages used raw-health scoring and could miss failed samples. Beta.2 corrects those tools and the time-over loss bug; its population win/comeback rates have not yet been established.

## Tools
- In a freshly extracted game, `run_match.py` and `crash_scan.py` can panic with "Unable to add character" (a quirk of the engine's command-line quick match, not of normal play); see [TESTING.md](TESTING.md).
- The palette judge (`pal_judge.py`) reads only the stand sprites, so a palette that breaks only other sprites is not caught.
- Several tools assume the author's layout (`chars_fix` overlays, a generated `select.def`). Some characters in that roster only load thanks to local
  overlay fixes that are not part of this repository.
- Windows only. Other systems are untested.

## Clash Watch

New in 0.10.0-beta.1 and tested only by automated runs. Twelve fighters crowd a 4:3 screen, about half of the
skill captions are generic (Strike, Technique) because many characters name only their specials, a round between
teams a whole tier apart can end in about a minute, and tag modes are not directed. An error hands every fighter
back to its own AI and the round ends as a normal watch fight (`CLASH ERROR` in `woo/logs/brain.log`).
Full list: [CLASH.md](CLASH.md#known-limits).
