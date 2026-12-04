# Character sidecar: `woo.json`

A fighter can tell Woo Force Next who it is. Put a `woo.json` next to the character's `.def`; the roster
analyzer merges it into the generated profile and the brain and the Clash Watch director read it from there.
Every key is optional. A character without the file is analysed from its code as before.

Register one character without touching the other 995:

    python woo/tools/roster_analyzer.py --only "chars/<folder>/<file>.def"

It must also have a line in `data/select.def`.

```json
{
  "schema": 1,
  "tier": 4,
  "persona": "tactician",
  "series": "original",
  "mode": "pilot",
  "lore": {
    "key": "kiln",
    "groups": ["ember guild"],
    "partners": ["ash"],
    "rivals": ["frost"]
  },
  "lines": {
    "intro": ["The furnace is lit."],
    "win": ["Cooled and done."],
    "clash": ["Hold!"],
    "clash_win": ["Too slow."],
    "followup": ["Mine."],
    "partner": {"ash": ["Together, Ash."]},
    "rival": {"frost": ["You again."]}
  },
  "clash": {
    "skills": [
      {"name": "Kiln Jab", "state": 200, "class": "normal", "coins": 1, "base": 4, "coin": 4, "reach": 40, "kind": "blunt"},
      {"name": "Slag Wheel", "state": 1000, "class": "special", "coins": 2, "base": 4, "coin": 5, "reach": 60, "kind": "slash"},
      {"name": "Core Breach", "state": 3000, "class": "super", "coins": 3, "base": 6, "coin": 6, "reach": 70, "kind": "pierce", "power": 1000}
    ],
    "guard": 120,
    "dash": 100,
    "resist": {"slash": 1.0, "pierce": 0.5, "blunt": 2.0}
  }
}
```

| Key | Meaning |
|---|---|
| `tier` | 1 (street) to 6 (cosmic). Sets reaction, skill and the tier scaling. |
| `persona` | `effortless` `tactician` `zoner` `rushdown` `warrior` `berserker` `trickster` `brawler` |
| `series` | Fandom name used for the select screen order and for team resonance. |
| `mode` | `pilot` (the brain drives it) or `coach` (its own AI drives, the brain advises). |
| `lore.key` | Unique name other characters refer to in `partners` and `rivals`. |
| `lore.groups` | Factions. Teammates sharing a group resonate. |
| `lore.partners` | Canon partners: unison supers, combo relays, clash follow-ups. |
| `lore.rivals` | A rival on the other side makes a fated clash. |
| `lines.*` | Captions. One is picked at random; `partner` and `rival` lines are keyed by lore key. |
| `clash.skills` | Clash Watch kit. `state` is the state number the skill starts in, `class` is `normal`, `special` or `super`, `coins` 1-4, `base` and `coin` are the power numbers, `reach` is the distance in 320-wide screen units at which it connects, `kind` is `slash`, `pierce` or `blunt`, `power` is the meter cost. |
| `clash.guard`, `clash.dash` | State numbers to use for a guard pose and a dash-in. Defaults: 120 and 100. |
| `clash.resist` | Damage multiplier per `kind` (2.0 weak, 1.0 normal, 0.5 resistant). |

Unknown keys are kept in the profile under `sidecar` and ignored, so a newer forge can ship more than this
reader knows.
