# How it works

The brain is one Lua mod (`external/mods/woo_brain.lua`, hooked on Ikemen GO's per-frame `loop`) plus one ZSS file (`data/woo_brain.zss`)
that runs inside every fighter. Lua cannot press buttons or set a fighter's variables directly, so the two talk through character *maps*:
Lua writes `map(_woo_keys)`, `map(_woo_atk)` and friends, and the ZSS turns them into `assertInput`, `attackMulSet` and `ctrlSet`.

```text
roster_analyzer.py  --reads-->  your characters' move lists and AI   --writes-->  woo/roster/chars/<slug>.json
profiles.ini + lore.txt + duos.txt + series.txt  --merged by the analyzer into-->  tier, persona, partners, rivals

every fight tick:   observe -> morale -> power gate -> fighting spirit -> super watch -> decide (overmind or pilot) -> AI hold -> keys
```

## Modes

| Mode | Used when | What the brain does |
|---|---|---|
| **overmind** (default) | The character has any AI of its own | Keeps that AI fighting and layers decisions on top: guarding, spacing, defence against grabs, teamwork, identity moments. It holds the character's AI off for a few ticks when it wants to perform a move itself. (A/B tests showed hand-tuned MUGEN AIs beat a from-scratch pilot on their own moves.) |
| **pilot** | The character has no AI at all but has moves | Plays the character through a virtual controller by performing its real command inputs from the parsed move catalog, so the character's own State -1 rules decide what comes out. The brain also pilots a fighter temporarily to hold back a looping finisher (see below). |
| **coach** | Only when forced with `-woo.p<N> own` | Only sets the AI level by tier and applies power scaling (used for A/B tests). |
| *off* | The character has no generated profile, or `-woo off` | The brain does nothing for this fighter. |

## Tiers, personas, lore

- **Tier 1-6** (`profiles.ini` rules, `[override.*]` per character): reaction frames 16 down to 3, skill 0.35 up to 0.96, AI level 4 to 8,
  attack multiplier 0.86 up to 1.20, defence multiplier 0.90 up to 1.15 (0.80-1.30 and 0.85-1.25 before 0.10.0: the wider table
  made a two-tier gap a 92% round win on the fixed-seed ladder, see [TESTING.md](TESTING.md)).
- **Persona** (eight): numbers for aggression, guard chance, preferred range, jump, dash, projectile appetite, meter appetite, combo
  continuation, punishing, taunting and how much it helps teammates. `lore.txt` can override the persona per character.
- **Lore** (`lore.txt`, `duos.txt`): factions, canon partners and canon rivals. Partners relay each other's combos, rescue each other and
  open supers together; rivals hunt each other. Strangers start with little knowledge of each other's moves (*familiarity*) and scout; the
  clever ones adapt between rounds.
- **Sidecar** (`woo.json` next to a character's `.def`, see [CHARACTER-SIDECAR.md](CHARACTER-SIDECAR.md)): a character can state its
  own tier, persona, lore, lines and clash kit. The analyzer merges it into the profile; it wins over the guessed values.

## Finisher discipline

A super of 1, 2, 3 or 4 bars may start once an enemy is under a share of its life: `(0.24 + 0.20 x the persona's super appetite, adjusted
by traits and matchup)` times 1.0 / 0.82 / 0.66 / 0.55. Also allowed: the fighter itself is in trouble, or a canon partner opens one.
The gate stays open 1.5 s after its reason ends.

How it is enforced:

1. While the gate is shut the fighter's power is **clamped** just under the cost, and what it really earned is banked and paid back later.
2. Some supers start anyway (their true entry threshold is lower than their cost). The **super watch** cancels them on the first tick, hands
   control back, and learns a lower ceiling for that character (`woo/roster/gate_learned.tsv`, written at runtime).
3. A 1-bar move that is cancelled three times in 3 s is a spammed kit move, not a super: it is freed for good.
4. A 2+ bar finisher the character's AI keeps retrying is not freed. From the second cancel the brain **pilots** that fighter until the gate opens.
5. The gate is forced shut during every intro, and the clamp is released while a ctrl-less state is charging power.

## Comebacks

Round results come from the engine's per-player `win()`, `lose()` and `drawGame()` flags once round state reaches 4, after hit resolution settles. Remaining health does not identify a winner across fighters with different maximum health. The result feeds both the adaptation rate and the count of lost rounds; draws do not increment that count.

- **Second wind:** after losing a round, the weaker fighter gets `min(0.50, (0.10 x min(tier gap, 3) + 0.25 x how badly it lost) x min(rounds lost, 2))`
  on top of its attack and defence.
- **Fighting spirit:** once per round, at 25% life, a swing of 4-16% to attack and defence, bigger for the underdog.

## Morale

Every fighter carries a morale value from -1 to +1 that starts each match at 0.

- It rises with damage dealt (1.6 x the share of the enemy's life taken) and a knock-out (+0.25), falls with damage taken (2.0 x the
  share of its own life lost) and a fallen teammate (-0.25), and drifts back towards 0.
- Meeting a canon rival (+0.10), an opponent it has a losing record against (+0.10) or one it leads by three or more recorded rounds
  (+0.05) starts it a little up.
- Between rounds half of it carries over, plus 0.15 for the round's winner and minus 0.10 for the loser.
- Persona and traits bend it: a berserker or feral fighter turns half of every setback into anger, a proud one feels setbacks less and
  comes back from a lost round fired up, a loyal one feels a teammate's fall harder, an effortless one barely moves.
- What it changes: reaction time by up to 8% either way, and past +0.6 (**FIRED UP**) or -0.6 (**RATTLED**) aggression, super appetite and
  guarding shift. Both are announced with a caption. Morale never touches the attack or defence multipliers.

## Team resonance

Teammates that belong together fight better together. Each teammate adds to a fighter's attack and defence: 3% for a canon partner,
2% for a shared faction, 1% for the same series, and 2% more when a team of three or more is one set. The total is capped at 8% and
set at the start of each round. A caption names the bond (PARTNERS, the faction, the series) once a round after the opening lines.
1v1 fights have none.

## Record between fighters

`woo/roster/rivalry.tsv` (written at runtime, not shipped) keeps who beat whom, per round, between any two characters that have met.
Each recorded round adds 0.04 familiarity (at most 0.30), so old opponents scout less; three or more recorded rounds add lines about the
record to the opening banter, and a losing record is a grudge that starts morale up. `-woo.rivalry <file>` points it elsewhere and
`-woo.rivalry off` disables it; the test runner uses a throw-away file so tests never write the player's record.

## When something else drives the fighters

A mod that sets `woo_brain.director = '<name>'` takes the fighters over (Clash Watch does, see [CLASH.md](CLASH.md)). The brain stands
down the same tick: it releases held input, pays back gated power, hands the AI level back and stops ticking. When the field is cleared
the brain resumes with the fighters it already knows.

## Errors

A Lua error inside the brain costs one round, not the session. The brain logs `ERROR <n> (brain off until the next round ...)`, hands
every fighter back to its own AI with its banked power, keeps writing the round result, and switches itself on again when the next round
starts (`brain back on (round N)`). Three errors in one match keep it off until the next match; the count starts over with each match.

For anyone editing the Lua: in the engine's Lua (gopher-lua 1.1) an error caught by `pcall` detaches every local that a closure has
captured in the functions still running on that thread, so after it the function and its closure no longer see each other's writes to that
local (stock Lua 5.1 keeps them shared). State that must survive a caught error lives in tables, and the `pcall`s that run during a fight
are guarded so they only fail on a real fault. `tests/test_brain.lua` and `tests/test_clash.lua` run under both Luas.

## Watch-mode stall breaker

Watch matches run with infinite round time. After 2 minutes, if less than 10% of all fighters' life was lost in the last 60 s (or after 6 minutes),
the round ends as a time over decided on life.

## The log

`woo/logs/brain.log` (change it with `-woo.log`): the version at start; per round, a `round N start` line per fighter (mode, tier, persona),
a `perf` line (brain cost) and the identity and adapt summaries; and per super `super ...`, `super VETO`, `super FREE`, `super HOLD`,
`gate OPEN ... why=...`, plus `STALL`, `resonance P<n> +<n>% <bond>`, the morale range in the identity line and any `ERROR`. The file
is opened once per session. Test flags: `-woo.trace N`, `-woo.verbose`, `-woo.p<N> own|pilot`, and `-woo.seed N`, which seeds the
brain's random choices (the seed in use is printed in the first line; the characters' own AI and the engine keep their own randomness,
so a seed narrows a comparison, it does not replay a fight).
