# Clash Watch

Clash Watch is a cinematic AI-versus-AI watch mode with two kinds of battle. **LIVE** (the default): every
fighter fights for real at the same time, in duels spread across the stage, and a camera follows the best fight
(see Live battlefield). **TURNS**: a director plays the fight as a chain of staged scenes, the way a Limbus Company fight plays out: both fighters dash in
with afterimages, their skills meet in a multi-beat clash with impact freezes, sparks, screen shake and a
clang on every beat, power numbers roll over their heads, the loser of each beat loses a coin, and the
winner's real move lands on the loser. Canon partners jump in with follow-ups, rivals meet in fated clashes,
and a team built from one series or one lore group fights with resonance.

Teams go up to **6 a side**, as in Limbus Company; 6 vs 6 between two lore-matched teams is the main
product, 1 vs 1 still works as a duel.

The rules engine is `external/mods/woo_clash_rules.lua` (pure Lua, no engine calls). The director and the
scenes are `external/mods/woo_clash.lua`; the live battlefield is `external/mods/woo_clash_live.lua`; the overlay (letterbox, captions, coins, banners, numbers) is
`external/mods/woo_clash_show.lua`. The director drives the fighters through the clash block at the end of
`data/woo_brain.zss` (bridge maps below).

## Starting it

- Menu: two entries sit right after WATCH in the main menu.
  - **CLASH WATCH 6V6**: one press. Two lore-matched teams of 6 are picked for you (a canon set from one
    series, against its rivals or a second set; random each time) and the fight starts at once on a random
    stage, one round, then back to the menu.
  - **CLASH WATCH PICK**: Watch mode's select screen, then the setup screen (below). The select screen asks
    only the TEAM SIZE of each side (left/right, 1 to 6, side 2 after side 1 has picked); there is no SINGLE /
    SIMUL / TURNS / TAG choice, since LIVE or TURNS is the setup screen's BATTLE row. The fight fields exactly
    the fighters picked (fighters 5 and 6 of a side join as attached characters). Two single fighters stay a
    1 vs 1 duel.
  With motifs that draw the menu as one picture per item (this pack's Jump Force motif), both entries show
  the WATCH picture with a CLASH WATCH card drawn over the WATCH tile (6 VS 6 or PICK YOUR TEAMS). With a
  text motif they read CLASH WATCH 6V6 and CLASH WATCH PICK. The motif files are not edited; the entries are
  added to the loaded menu at start-up.
- Setup screen (after PICK's select screen; the choice is kept for the session and CLASH WATCH 6V6 uses
  it too). Up/down chooses a row, left/right changes it, confirm or back starts the fight from any row (the
  cursor opens on BATTLE: one confirm press starts a LIVE battle with the last setup).
  - **BATTLE**: LIVE (default, everyone fights at once) or TURNS (staged turn-based clashes).
  - **TEAMS**: AS PICKED (default), or FILL TO 6: a side with fewer than 6 gets the best lore matches
    (canon partners first, then lore group, then series).
  - **MATCHUPS**: who each fighter goes for: in TURNS decided at the start of every turn, in LIVE the duels
    (see Live battlefield for how each mode switches partners).
    - MIX-UP (default): a fresh foe every turn: the one this fighter has faced least, never last turn's foe
      when another stands, and spread out so one fighter is not swarmed; a canon rival weighs a little more.
    - ROTATE: the lineups shift one place every turn (turn 1: slot 1 meets slot 1, turn 2: slot 1 meets
      slot 2, ...), so every pairing comes round.
    - SET PAIRS: your pairs, one row per side 1 fighter (who faces who). They hold every turn while both
      stand; a fighter whose foe is down, or who has no pair, mixes it up.
    - BY STYLE: each fighter by its own style: a canon rival 80% of the time, else its persona's aim (the
      weakest, the strongest or the most broken foe).
  - **LINEUP**: BY ROLE (the tactical formation below) or AS PICKED (first pick nearest the centre, in
    pick order, whatever the fight does).
  Whatever the mode, an attacker whose target has not acted yet this turn meets it in a clash.
- Command line: `-woo.clash 1` turns the director on for every match; `-woo.seed N` makes the fight
  reproducible. `run_match.py --clash --seed N` passes both.
- Lua: setting the global `WOO_CLASH_FORCE = true` from a module (or `WOO_CLASH_SEED = N`) does the same.
  With the director on, `WOO_CLASH_TEAMS = {{defs}, {defs}}` fields exact teams of up to 6 and
  `WOO_CLASH_AUTO = {size = n, seed = s}` fields lore teams (command-line launches).
  `WOO_CLASH_SETUP = {battle = 'live'|'turns', match = 'mixup'|'rotate'|'pairs'|'style', lineup = 'role'|'order', fill = bool,
  pairs = {[1] = 2, ...}}` sets the setup without the screen (pairs by pick slot: side 1 slot to side 2 slot).
- Watching one: `python woo/tools/clash_check.py --show [--size 6] [--seed N]` runs one seeded lore-team
  fight in a normal window with sound at normal speed and prints the teams it launched.

## Teams of up to 6

The engine has 4 fighters a side in players 1-8. Fighters 5 and 6 of a side ride the stage's attached
character slots (players 9-12): at launch the director writes a copy of the chosen stage to
`woo/logs/clash-stage-<log name>-a.def` (or `-b.def`, alternating, because the engine reuses a loaded stage with the
same path) with `attachedchar` lines for them. Every value in the copy that names a file next to the
original stage def is rewritten to that folder, so the copy loads the same art and music; the stage's own
attached characters are left out. Nothing in `stages/` is written. The copy is added to the stage list as
hidden: it is not in the stage menu or the random pool.

Attached fighters load neutral and on standby. The director recognises each one by its character name
(against the defs it asked for, so a slot order change does not matter), and the bridge puts it on its side
(`_wc_team`: `modifyPlayer` teamside plus `tagIn`). From there it is a full fighter: targets, hits, the
ledger and the HUD treat it like the others.

Knock-outs: the engine ends the round when every fighter of a side in players 1-8 is down; players 9-12 do
not count. So when the last of a side's players 1-8 is beaten on the ledger while an attached teammate still
stands, that fighter is **held down**: life 1, lying in common state 5150 (which never gets up and cannot be
hit), shown as K.O. on the HUD. It falls for real once its side's ledger is wiped, which ends the round.
Attached fighters fall for real when beaten. If the held fighter's side wins, the engine stands it up for
the win pose.

Fail-open with attached fighters: on an error the director hands every fighter back (AI 8, inputs restored),
attached fighters included, and a held fighter gets back up; the round then ends the normal way, when one
side's players 1-8 are all down. `clash_check.py --fault` proves it at 6 vs 6 with an injected error while a
fighter is held down.

With none of these the three modules load and stay inert: no hook does anything and no map is written.

## Live battlefield (BATTLE: LIVE)

Everyone fights at once, for real. The Woo brain keeps piloting players 1-8 and the engine AI players 9-12; the
director (`woo_clash_live.lua`) does not move anyone or decide hits, it directs:

- **Duels.** The standing fighters are paired by MATCHUPS: every fighter of the larger side takes exactly one foe
  on the smaller side, and every fighter of the smaller side gets at least one, as evenly as it goes (a 6v4 is four
  duels, two of them 2-on-1). A duel already under way is kept when the battlefield is paired again.
  - MIX-UP: every 10-16 s the two longest-running calm duels (nobody in hitstun, both at least 6 s old) swap partners, the
    pairing each fighter has faced least winning.
  - ROTATE: every 15 s every duel shifts one place in the lineup.
  - SET PAIRS: your pairs, all fight long; BY STYLE: canon rivals together first.
  - A fall: the fallen fighter's foes are paired again at once.
- **Who can hit whom.** Each fighter can be hit only by its current duel foes, their helpers and projectiles
  included (bridge `_wc_hb1..3`, the engine's `hitBy` by player number); every other hit passes through. There are
  three slots: a fighter with more foes (the last one standing) is open to the nearest three. The
  brain sees only the duel foes as enemies (`woo_brain.duel`). A character's own AI and the engine's auto-turn
  go for the nearest enemy, so while another enemy stands nearer than the duel foe the brain walks the fighter past
  it to its foe, with no push and a slightly quicker stride while it passes.
- **Engage rush.** A fighter standing idle more than 170 units from its nearest duel foe for 40 ticks dashes in:
  a glide at 9 units a tick with an afterimage and no push, stopping 75 units in front of the foe and turning to
  face it. It covers the attached fighters (engine AI) and characters whose own AI only looks at the nearest enemy.
- **Lanes.** The duels are ordered by where they stand and drift (only while their fighters are idle) towards
  lanes up to 170 units apart, so fights do not pile into one crowd.
- **Camera.** Every duel has heat: damage dealt (by share of life), trades, attacks meeting hitstun, supers,
  low life, canon rivals, 2-on-1. The camera frames the hottest duel (zoom 1-1.9 by how far apart its fighters
  are), takes in a second one when it is at least 70% as hot, holds each shot at least 2 s, switches when another
  duel is clearly hotter (1.25 x + 4), lingers 1.5 s after the action cools and pulls wide when the battle is calm.
  A K.O. cuts to its duel at once.
- **Highlights.** K.O. (white flash, hitstop, shake, K.O. call-out), big hits (12% of life or more: the share
  pops over the fighter), supers (a SUPER MOVE banner on the focused duel, a SUPER call-out elsewhere; simul
  teams share one power bar, so one call-out per side), trades (rare: both sides of a duel take a fresh hit within 20
  ticks: CLASH!), guard breaks (four blocked hits within 5 s: the fighter cannot guard for 1.5 s, GUARD BREAK!),
  the first exchange of canon rivals (FATED CLASH banner), VS tags on partner switches, and the
  strongest resonance per side plus up to two rival pairs as opening banners. The team HUD shows real life and
  marks the focused duel.
- **Pace.** Damage is the engine's own, with the brain's tier scaling. The director multiplies every bit of life a
  fighter loses (hits, helpers, projectiles, throws) by the battle pace, as extra life loss that never goes below 1
  life (the next hit knocks out): x1 at 1 a side, 1.6 at 2, 1.8 at 3, 2.0 at 4, 2.4 at 5, 2.8 at 6, because a crowd
  lands fewer hits. From 60 s on, every 20 s the multiplier grows 25% (SUDDEN DEATH banner on the first step). It is
  done in Lua on purpose: `DefenceMulSet` means the opposite for MUGEN-format characters (Ikemen `mulType` 0 sets
  1/value, and the `defenceMul` trigger reads 1 until the fighter is hit) and a root's `AttackMulSet` misses the
  damage its helpers deal. Measured: a 6v6 Team 7 and friends against the Akatsuki ends in about 135 s with ten K.O.s,
  the first at 39 s.
- **Timer and the end.** The round timer is frozen for the first 4 minutes (every live fighter asserts the freeze),
  then runs out the normal way. The brain's stall breaker (forced time over after two quiet minutes) stands aside
  while a live battle runs. The
  last of a side's players 1-8 is held down at 0 life (lying, untouchable, K.O. on the HUD) while an attached
  teammate stands, and falls for real once the side's attached fighters are down, as in TURNS.
- **Fail open.** Any Lua error in a tick is logged as `CLASH ERROR ... (live: duels lifted ...)`, the duel
  limits and maps are cleared and the round goes on as a normal watch fight.

Log lines: `live take ... pace`, `sudden death step n t N damage xM`, `live blocks n guard breaks n pace xP extra damage n`, `setup: battle live, matchups ..., lineup ...`, `duels start|switch|rotate|fall t N:
P1 vs P4, P3+P5 vs P2, ...`, `moment ko|bighit|super|clash|fated P<n> t N`, `hold P<n>`, `live perf avg ... ms max ... ms
slow n` (every 10 s) and `live release (why) after N ticks: switches, focus (camera cuts), holds, passes, rushes, sudden, moments`.
Test aids: `WOO_CLASH_POSLOG = n` logs every standing fighter's world x, move and state type, life and duel foes
every n ticks (`livepos`), `WOO_CLASH_FILM` saves frames, `WOO_CLASH_BRAINTRACE = n` turns on the brain's decision
trace.

## Authority and safety (TURNS)

- The director's ledger is the damage authority. Every tick the engine life bars are set from the ledger
  (scaled to the fighter's life), and meter bars from the ledger meter.
- One controller per fighter: while it owns a fighter the director sets `woo_brain.director = 'clash'`, which
  makes the brain stand down; on release it sets it back to `nil` and restores each fighter's AI level and
  input mapping.
- A fighter whose ledger reaches 0 is knocked out for real (or held down, see above): the director clears
  the bridge's no-KO flag and sets the engine life to 0, so the engine plays the KO and ends the round. If a
  fighter is still standing after that, the bridge kill map fires; as a last resort the round timer is ended.
- The engine's fight screen (life bars, timer, combo counters) is hidden while the director owns the fight
  (`setFightScreenElements`) and restored on release, before the KO and win screens; the team HUD replaces it.
- Fail open: every scene has a tick budget and a watchdog. A scene that overruns is cut and the fight moves
  on. Any Lua error is caught, logged as `CLASH ERROR ...` in the brain log, and the director releases every
  fighter, so the round finishes as a normal watch fight.
- Rounds are bounded: from the sudden-death turn on, damage climbs every 4 turns.
- Off by default; normal modes are untouched. The director refuses tag modes with standby fighters.

## Turn flow

Labels as in the rules table below: the turn structure (speed order, clash or one-sided attack, coin beats,
stagger and panic skips) is **extracted**; the staging (camera, letterbox, banners, captions, effects) and
the follow-up step are **designed**.

1. **Opening** (designed). Both sides walk into a tactical formation (below). Resonance banners
   (the strongest three per side, with a caption line from the character's sidecar), rival call-outs, or a
   plain CLASH WATCH card.
2. **Turn** (extracted: speed rolled in a range each turn; designed: targets committed at the turn start,
   by the setup's MATCHUPS).
   The wide shot: everyone walks to their formation place for this turn, each fighter's speed die and target
   name riding over its head as it moves, the
   turn strip (up to 6 fighters) with the order. Panic and sudden death are announced here. A fighter whose
   target falls before it acts picks again.
3. **Actions** (extracted: one-sided attack, panic and stagger skip a turn), fastest first. A fighter who is panicking or staggered skips. Otherwise it picks a target
   and a skill:
   - If the target has not acted this turn and can act, the two **clash**.
   - Otherwise it is a **one-sided attack**: the target guards, evades or simply takes it.
4. **Clash** (extracted flow; staging designed). Letterbox in, background dims, the camera eases onto the pair and follows them,
   each fighter's name rides over its head, the banner reads CLASH (or FATED CLASH), captions show both skills with their coin
   pips, supers flash. Both fighters walk or run out of their lines to marks either side of the open centre, then dash in and
   meet there; a one-sided attack brings the target a step out of its line and the attacker to its own mark first.
   Every beat both sides toss their remaining coins; the higher power wins the beat and the loser loses a
   coin (the beat plays both fighters' poses, an impact freeze, a spark at the contact point, shake, a
   clang, and the power numbers lock with the winner in gold). The beats get faster as the clash goes on.
   When one side is out of coins the winner's skill plays as a real move from the character's own states
   and its remaining coins land, each with a damage call-out.
5. **Follow-up or assist** after a won clash (designed, see below).
6. (designed) A killing blow freezes the screen for 20 ticks under a white flash and a K.O. call-out; the engine KO follows. (Not engine slow motion: below 60 logic ticks a second the engine draws frames that run no Lua, so the overlay would flicker.)
   After each scene the fighters go back to their places while the next scene opens (a long way back is a run,
   facing the way they go); the fighters not in the scene hold their lines and turn to watch. Between scenes
   idle fighters shift their footing around their place, and a fighter standing in an enemy's space eases back
   to its own side, so bodies never stay stacked.
7. (extracted) When every living fighter has acted, the next turn starts. The round ends when a side has no one left.

### Formation (designed)

Each turn a side recomputes its line from who its fighters are and how the fight is going (LINEUP BY ROLE;
AS PICKED keeps the pick order and only the spacing below applies):

- **Role** sets how far forward a fighter stands: rushdown and berserker lead, brawler and warrior next,
  effortless and trickster in the middle, tacticians and zoners at the back. A kit that is mostly ranged
  pulls a fighter back, a higher tier pushes it forward.
- **Condition**: below 60% life a fighter steps back a little, below 35% a lot; a staggered or panicking
  fighter drops to the back.
- **Momentum**: the side with the higher average morale presses its front forward (up to 16 units) and
  the other gives ground, never closer than 66 units from the centre: the centre stays an open arena where
  the exchanges are played.
- With four or more a side, the first half (rounded up) is the front rank and the rest stand behind it,
  drawn behind and out of focus. Neighbours stand up to 42 units apart, closer when a side giving ground would
  otherwise reach past 290 units from the centre. A duel stands 74 units from the centre.

Fighters move on their own legs. A short way is a walk facing the enemy (the director holds forward or back
through the input bridge, and gives a fighter it put back to idle its control again so the walk answers); a
long way is the character's run, facing the way it goes. A fighter on its way passes through the others
(no player push, drawn behind them) instead of shoving into a crowd, arrives with a short glide, and slides the
rest of the way at walking or running pace if its walk or run does not move it (the keys stay held, so the
animation keeps playing).

## Rules and numbers

Labels: **extracted** = read from the installed game's data and text (the Extracted list of the Limbus
study); **designed** = chosen for this mode (including the community-documented figures the study lists as
not extracted).

| Rule | Value | Label |
|---|---|---|
| Speed is rolled each turn between a min and a max; fastest acts first | per tier below | extracted |
| Tier HP (ledger points) | T1 84, T2 90, T3 96, T4 102, T5 108, T6 114 | extracted range (60-108 base plus level), values designed |
| Tier speed range | T1 2-6, T2 3-6, T3-T4 3-7, T5-T6 4-8 | extracted range, values designed |
| Tier power bonus, added to the skill's base power (so to every beat's power) | T1 -2, T2 -1, T3 0, T4 +1, T5 +2, T6 +3 | designed (the game has a level-difference correction; its constant was not extracted) |
| Skill = base power plus coins; each head adds the coin's power | normal 3 + 2x4, special 4 + 3x4, finisher 5 + 3x4, super 6 + 4x5 | extracted shape (1-4 coins, base 3/4/5, coin mostly 4), super designed |
| Head chance | 50% + morale/100 + persona + resonance, clamped 10%-90% | min/max per coin extracted; 50% + morale is community, designed |
| Clash beats: loser of a beat loses a coin, clash continues while both have coins | max 14 beats; 3 ties in a row break at random | extracted flow, cap designed |
| Longer clash, harder hit | +3% winner damage per clash beat | extracted rule, figure designed |
| Damage | coin power x 0.42 x team pace x resistance x persona | designed |
| Team pace (by the larger side) | 1v1 0.80, 2v2 1.00, 3v3 1.15, 4v4 1.45, 5v5 1.25, 6v6 1.20 | designed |
| Resistances | 2.0, 1.0 or 0.5 per slash / pierce / blunt | extracted |
| Stagger thresholds (HP fractions) | T1-T2 70/40/20, T3-T4 65/35/15, T5 65/35, T6 60/30 | extracted sets |
| Staggered: cannot act until the end of the next turn; takes more damage | x1.5, x2.0 if pushed past the next threshold | extracted rule, multipliers designed |
| Morale on clash win / loss | +3 plus clash count (max +7) / -3 | extracted events, values designed |
| Morale on kill / ally kill / ally death | +10 / +5 / -10 | extracted events, values designed |
| Morale range, panic | -45..+45; at -30 or lower the fighter panics, skips its next action, then gains +15 morale | panic extracted, values designed |
| Meter: supers cost meter | +40 per beat, +120 for a clash win, +3 per damage taken; super costs 1000 | designed (the game pays E.G.O with morale) |
| Super choice | with the meter, when the target is at half life or lower or morale is 20+: 70% | designed |
| Guard / evade on a one-sided attack | by persona; a guarded coin does half damage, an evade dodges a coin | defensive skills extracted, values designed |
| Target choice | at the turn start: a canon rival 80% when one stands, else by persona (weakest, strongest, broken, any) | designed |
| Sudden death | from turn 14 (+1 per extra fighter a side) damage x1.5, +0.5 every 4 turns | designed |

Personas (designed; from the roster profile) shape a fighter: speed bonus, head bonus, guard and evade chance, damage
and target choice. Effortless +1 min speed, tactician +3% heads, berserker +10% damage and -3% heads,
rushdown and trickster +1 max speed with high evade, warrior and brawler +5% damage.

## Resonance (designed, from the extracted resonance idea)

Resonance is computed per side at the start of the round and shown as banners in the opening, then as tags
on each fighter's plate.

| Banner | When | Bonus |
|---|---|---|
| Series (`NARUTO`, `ONE PIECE`, ...) | 2+ fighters of one series (collective buckets like "misc" do not count) | SET: +3% heads |
| Group (`KONOHA`, `AKATSUKI`, `STRAW HATS`, ...) | 2+ fighters sharing a lore group (only the largest group per set of members is announced) | SET: +3% heads |
| Partners (`NARUTO & SASUKE`) | canon partners (`lore.partners`) on one side | BOND: +3% heads |
| PERFECT RESONANCE | the whole side is one set | PERFECT: +1 speed |

Heads bonus is capped at +6%. Measured with the balance test: a full set beats an otherwise equal mixed
team 70% (2v2), 73% (3v3), 80% (4v4), 78% (5v5) and 76% (6v6), so the bonus matters and a mixed team
still wins its share. A whole team one tier up wins 88% of 4v4 and 94% of 6v6 rounds: a tier gap compounds
over six fighters. For comparison, one tier up wins about 82-86% of 1v1 rounds (the lower tier's upset
rate is 14-18%).

## Follow-ups and assists (designed)

After a clash win, one teammate of the winner may join in on the loser:

| Kind | Who | Chance | Strike |
|---|---|---|---|
| FOLLOW-UP | a canon partner of the winner (`lore.partners`) who can act and has not helped this turn | 80% | its third skill, all coins, 45% damage; +3 morale to both partners |
| ASSIST | a teammate sharing a lore group or a series | 25% | its second skill, all coins, 35% damage |

The helper dashes in under its own banner (CANON PARTNERS / TEAM ASSIST) and the strike plays as its real
move. A partner is always picked over a plain teammate.

## Fated clash (designed)

Two canon rivals (`lore.rivals`, either direction) on opposite sides prefer each other as targets. When they
clash it is a FATED CLASH: each side gets +1 coin, both get +5 morale, and the beats play slower and bigger.
Rivals are called out in the opening.

## Kits (designed)

Skill names: a move whose name is a placeholder (`Combo 2 - 1`, `Special 3`, `Start`, `Down + B`, a hit
counter, a button name, or a stray comment fragment such as `boxes at the same time.`) is never shown as a
skill and is never picked as a finisher while the character has moves with real names; named specials and
supers come first. Input notation in front of a name (`Down + C`, `C -`, `236C`), a trailing `- Start` and a
trailing hit counter (`- 1st Hit`, `: Hit 2`) are cut. A placeholder that has to be used shows a slot label
(Strike, Technique, Signature, Ultimate). Over the 996 roster profiles, 56 of 3972 derived skill names still
contain a word like "combo" or "normal", and those are real move names (Sadistic Combo, Detroit Combo).
1833 of the 3972 are slot labels: many characters name only their specials, so their normals show as Strike.

Each fighter's kit is derived from its roster profile (`woo/roster/profiles`): ground attacks only (no air,
charge, shadow, transform, taunt, intro or counter moves, no common states), classed by meter cost and
flags, scored by frame data and reach. Fast direct normals become the beat poses. A fighter with no usable
moves falls back to states 200, 210 and 230 (Strike, Heavy Strike, Sweep). The damage kind (slash, pierce,
blunt) is guessed from the move name.

An explicit kit in the character's sidecar (`clash.skills`, `clash.resist`, `clash.guard`, `clash.dash`,
documented in `docs/CHARACTER-SIDECAR.md`) replaces the derived one. Captions come from the sidecar `lines`
(`intro`, `clash`, `clash_win`, `followup`, `win`, and `partner` / `rival` lines keyed by lore key); without
them the skill name is shown. Captions are shown as written.

## Bridge maps (clash block of `data/woo_brain.zss`)

Lua cannot set positions, facing, invulnerability, the camera or effects, so the director writes maps and the
clash block applies them. Nothing in the block runs unless `map(_wc_on)` (TURNS) or `map(_wc_live)` (LIVE) is set
by the director.

| Map | Effect |
|---|---|
| `_wc_on` | the director owns this fighter (TURNS) |
| `_wc_live` | live battlefield: the block runs, the brain and the combo breaker stay on |
| `_wc_hb1`, `_wc_hb2`, `_wc_hb3` | live: the player numbers allowed to hit this fighter (stacked `hitBy` slots 5-7; 0 = unused) |
| `_wc_tf` | TURNS: on the conductor; LIVE: on every fighter, round timer frozen |
| `_wc_ng` | live: guard broken, no guarding for N ticks (counts down) |
| `_wc_mv` | one-shot step along the facing direction (own units) |
| `_wc_vx` | velocity along the facing direction while non-zero (dash-in) |
| `_wc_turn` | one-shot turn around |
| `_wc_inv` | no engine hit can touch the fighter this tick |
| `_wc_noko` | the engine may not KO the fighter |
| `_wc_kill` | one-shot real KO |
| `_wc_ai` | one-shot afterimage trail for N ticks |
| `_wc_dim` | darkened (out of focus) |
| `_wc_tint` | 1 gold, 2 blue, 3 red glow |
| `_wc_fl` | one-shot white impact flash for N ticks |
| `_wc_spk`, `_wc_spx`, `_wc_spy`, `_wc_sps` | one-shot fightfx spark (anim + 1) at an offset, with a scale |
| `_wc_cond` | this fighter is the conductor for screen-wide effects |
| `_wc_tf` | round timer frozen (conductor) |
| `_wc_zs`, `_wc_zx`, `_wc_zy` | camera zoom scale and position (conductor) |
| `_wc_bg` | background brightness multiplier (conductor) |
| `_wc_shk`, `_wc_sha` | one-shot screen shake, time and amplitude (conductor) |
| `_wc_hs` | one-shot impact freeze (conductor) |
| `_wc_team` | put the fighter on side 1 or 2 (attached fighters load neutral and on standby) |
| `_wc_home`, `_wc_hx`, `_wc_hv` | glide to x = `_wc_hx` (own units, stage centre 0) at `_wc_hv` per tick, then stop |
| `_wc_back` | back rank of the formation: drawn behind the front rank |
| `_wc_wx` | written by the fighter every tick: its world x (`pos x + cameraPos x`, own units) |
| `_wc_stop` | one-shot: stop horizontal motion (end of a dash, so momentum cannot carry into a foe) |
| `_wc_kb` | one-shot recoil: velocity away from the facing direction (a lost or tied clash beat) |
| `_wc_np` | on the way to a place: no player push, drawn behind the other fighters |
| `_woo_ctrl` | one-shot control: 1 gives it back (a fighter the director put to idle), -1 takes it (a run) |

The engine's Lua `changeState` only enters states a character defines itself and does nothing for common
states it inherits (run, hop back, idle, guard); the director enters those through `selfState` and sets the
control the state's own entry would.

The zoom position is in stage screen units times `cameraZoom()` and is re-aimed every tick at the middle of the
fighters in the shot, easing 12% of the way each tick (the overlay's call-outs ease the same way). The zoom scale grows with the camera width (team fights pull the camera wide), up to 2.4, so the pair
in focus is about as big as in a 1v1, and never so far that a fighter in the shot leaves it. The engine zooms about the ground line, so a fighter's feet at screen y
`my` land at `my - y * scale`: the shot puts the feet at 78% of the screen height and never moves the view
below the unzoomed screen's bottom edge, where the area under the stage floor starts (calibrated from logged
zoom numbers against engine frames). Overlay call-outs map stage points the same way.

**Render rate.** The engine runs Lua once per logic tick (60 a second) and clears the overlay's draw queue
after every rendered frame, so at a higher render rate (`Framerate` 144-280 in `save/config.ini`) the overlay
would show on one frame in two to five and flicker. While the director owns a fight it sets the render rate to
the logic rate in memory (`modifyGameOption`, never saved) and restores the player's value when it lets go,
on pause and at the round end (`CLASH render frame rate pinned to 60 (config 280)` in the log).

## Team HUD

The overlay draws one row per fighter, up to 6 a side: side 1 top-left, side 2 top-right (mirrored). A row
shows the fighter's speed die for this turn (greyed once it has acted), the name, a life bar with the stagger
thresholds marked (violet ticks) and a white trail for recent damage, and the state: STAGGER, PANIC or K.O.
(name struck through), otherwise the morale. The fighter in the current scene is highlighted. Rows are 23
units high in a 1280x720 overlay space (font 16 = 24 px at 1920x1080).

## Log

The director writes to the brain log (`-woo.log`, default `woo/logs/brain.log`) through one buffered handle,
flushed once per scene, never per tick. Lines start with `CLASH`: `take`, `fighter ... kit`, `resonance`,
`rivals`, one line per scene with its result, `watchdog: ...`, `release (...) after N ticks: scenes S
watchdog W perf avg X ms max Y ms slow K` (K = director ticks that took longer than one 60 fps frame),
`SELFTEST PASS (n checks)`, `launch <how> NvN stage ... | side 1: ... | side 2: ...` (team launches),
`hold P.. down` / `release hold P..`, `ko P.. down ... (attached)`, and after the release line
`perf phase max: sync / kills / pick / scene / cleanup / flush / draw` (the slowest tick of each phase, with
its tick and scene kind) plus up to 12 slow ticks as `tick:ms:scene`, and with screenshots on, `shot N kind
scene S tick T`. Times are wall clock (gopher-lua's `os.clock`, about 0.5 ms resolution). Every font size
and every glyph the overlay uses is loaded during the opening (one size per tick), because a glyph's first
draw at a size is rasterized on the spot (the K.O. call-out is the only size-56 text, first drawn mid-round).
Slow ticks seen in test runs come in bursts of a few seconds and hit every phase at once (sync, scene and
draw, once a plain log flush); other runs of the same fight stay under 4 ms for the whole round (6v6: 0.48 ms
average, 3.5 ms worst over 5005 ticks). They happen with one engine running as well as with two, so no
director phase explains them; the cause is not identified. A fail-open error is logged as
`CLASH ERROR ...`, which `run_match.py` treats as a failed match.

## Testing

- `lua5.1 tests/test_clash.lua` (also runs under gopher-lua): rules self-test, kit derivation on fixtures
  (including placeholder names), replay determinism, a balance Monte Carlo (tier upsets 12-48%, mirror
  40-60%, persona bounds, resonance at 2v2 to 6v6, a tier-up team at 4v4 and 6v6 wins 55-97%), pacing bounds
  from 1v1 to 6v6, a 2v2 and a canon 6v6 scenario (banners, follow-ups every round, fated clashes), and the
  lore team picker and fill (seeded, one lore key per match, partners first), and the match setup (each
  matchup mode over several turns, the lineup orders, the setup screen's rows, keys and wrap-around).
- In-engine self-test: the director runs the same self-test once per session and logs
  `CLASH SELFTEST PASS (n checks)` or `CLASH SELFTEST FAIL ...`. `-woo.clashtest 1` runs it at load.
- `python woo/tools/clash_check.py --quick` (five 1v1 cases: derived kit, fallback kit, explicit kit, a
  fated pair), `--teams` (2v2, 4v4 and a 6v6 Team 7 and friends against the Akatsuki: resonance, fated
  clash, 12 fighters, a knock-out of an attached fighter; follow-ups are required across the team matches),
  `--fault` (6v6 with a held-down fighter and an injected error: the round still ends with a winner),
  `--menu` (screenshots of the main menu with CLASH WATCH 6V6, CLASH WATCH PICK and WATCH selected, under
  the motif set in `save/config.ini`, copied unchanged next to a small select list so it boots in seconds,
  and what each entry arms), `--menu-flow` (picks CLASH WATCH 6V6 the way the menu loop does and plays the
  6v6 to its result), `--select-flow` (CLASH WATCH PICK through the real select screen, driven by the
  screen's own keys: team menu SIZE only, side 1 stops at 6, side 2 takes 3, nine picks, one confirm on the
  setup screen starts a LIVE 6v3 played to its result), `--pick-flow` (arms CLASH WATCH PICK, hands launchFight a 2 vs 2 pick, plays a scripted
  setup screen with SET PAIRS 1>2 2>1 and the lineup AS PICKED, and checks the fight is exactly 2v2 and the
  pairs hold while all four stand; it runs LIVE, so the duels must stay P1 vs P4 and P3 vs P2), `--live` (a 2v2 over two rounds,
  a 4v4 and a 6v6 played live: duels formed and switched, real knock-outs, an attached fighter's knock-out in the
  6v6, a winner, the round inside its cap and under 2 ms of director time per tick; round 2 must be taken anew and its
  camera must cut, since the director keeps one module table across rounds), `--menu-full` (the menu check with the player's whole roster, a slow boot), `--shots`
  (frames of every team run and one contact sheet per run in `artifacts/clash/`), `--json`. At most two
  engines run at once. It checks the match result, no `CLASH ERROR`, the self-test,
  the release line (round over, watchdog count, bounded length) and the expected scene types, and exits
  non-zero with a `failures` list.
- Test aids: `-woo.clashshots N` (or `WOO_CLASH_SHOTS = N`) takes up to 3 screenshots per scene type
  (banner, dash, impact, finisher, followup, ko, ...); `WOO_CLASH_KITFILE = {[pn] = 'file.lua'}` merges a
  profile fragment (as in `tests/fixtures/clash_kit.lua`) into a fighter; `WOO_CLASH_FAULT = {stall = n,
  error = m, afterHold = true, focusEngine = side}` makes action scene n hang, scene m raise an error, or
  the first scene after a fighter is held down raise an error; `focusEngine` sends every foe at that side's
  players 1-8 while any stands, so its attached fighters outlive them and the hold happens every run;
  `WOO_CLASH_POSLOG = n` logs every fighter's world x, state, facing, control and walk target every n ticks;
  `WOO_CLASH_FILM = {from = t0, to = t1, every = n}` saves a frame every n ticks (motion review);
  `WOO_CLASH_ZOOMLOG = true` logs the camera framing numbers; `WOO_CLASH_SETUP_KEYS = {'down', 'right', ...}`
  plays the setup screen (one action every 8 frames, then back) and `WOO_CLASH_SETUP_SHOTS = {frames}`
  screenshots it. This
  proves the watchdog cut and the fail-open hand-back (the match
  then fails in `run_match.py` on the `CLASH ERROR` line, by design; `--fault` reads the engine's own result).

## Known limits

- Tag modes with standby fighters are not directed (the match runs as a normal watch fight).
- LIVE: a character's own hard-coded AI can still swing at a nearer enemy now and then before the brain walks it
  past; those hits pass through. Projectiles aimed at someone else fly through too.
- LIVE: on a narrow stage six duels share little room, so neighbouring duels overlap at times (only duel foes can
  hit each other, so it reads as two fights side by side).
- Kits are derived from move data; a character whose move list names are misleading can pick odd skills
  (e.g. a combo string as a finisher). An explicit sidecar kit fixes that character.
- Damage kinds guessed from names are approximate.
- 6 a side on a 4:3 fight screen is crowded: the lines reach the stage edges and wide sprites still overlap
  their own teammates (the back rank is drawn behind and darkened to keep it readable).
- A follow-up or assist plays where the clash knocked the loser, which can be inside its own line; the
  fighters around it are darkened.
- While Clash Watch runs, the game renders at 60 frames a second whatever `Framerate` says (see Render rate).
- Scenes run one at a time (no simultaneous left/right exchanges).
- The one-press 6v6 picks its second team close in tier to the first and never fields a fighter against
  its own lore group; a pool too small for that falls back to the series.
- Round length depends on the matchup. Measured at 60 fps: 1v1 15-46 s (the 15 s one is a tier-4 fighter
  against a weak explicit test kit), 2v2 60 s, 4v4 83-84 s, 6v6 105-143 s (Team 7 and friends against the Akatsuki)
  and 141-176 s (a lore 6v6 from the menu), but a 6v6 with a whole tier between the sides ends in 65-90 s,
  because a tier gap compounds over six fighters.
- About half of all derived skill names are slot labels (Strike, Technique), because many characters name
  only their specials.
