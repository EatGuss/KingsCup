# Pitch Shift (working title) — repo conventions

A medieval fantasy football manager for GitHub Game Off 2026 (theme: SHIFT).
Goblins, orcs, trolls and elves play football while a thousand-pupilled Eye in the
sky judges each player, tilts the pitch, and twists players it dislikes into Wretches.

**Deadline: Dec 1 2026, 13:37 PST (Dec 2, 05:37 SGT).** Submit on itch.io, not just GitHub.
The design doc is the reference for *why*; this repo is the source of truth for *numbers*.

---

## Engine and language

- **Godot 4.7, GDScript only.** Godot 4 syntax — never Godot 3 (`@export`, `@onready`,
  `super()`, `Callable`, typed arrays, `.instantiate()`).
- **Static typing everywhere.** `var speed: float`, `func step() -> void`. Use `:=` only
  when the type is obvious from the right-hand side.

## Folder structure

```
res://
  sim/          Pure match simulation. No nodes, no scene tree.
  game/         Season loop: league table, fixtures, Eye and Citizens meters, club pick.
  data/
    defs/       Resource class scripts (species_data.gd, shout_data.gd, ...)
    species/    One .tres per species
    managers/   One .tres per manager race
    shouts/     One .tres per shout
    skills/     One .tres per skill
    formations/ One .tres per formation preset
    clubs/      One .tres per club
    balance.tres  Global tunables: hype events, favour events, thresholds, meters
  view/
    match/      Pitch, sprites, camera, sky and Eye, debug overlay
    ui/         Bottom panel, menus, league table, club select
  assets/       sprites/, audio/, fonts/
  tests/        Headless scripts
docs/           Technical notes (architecture.md, sim.md, tuning.md)
```

## The architecture rules

These are the rules that matter most. Don't break them to save time.

1. **`sim/` never touches the scene tree.** No `Node`, `SceneTree`, `Input`, `get_tree()`,
   or anything from `view/` or `game/`. Sim classes extend `RefCounted`.
2. **Fixed tick.** The sim advances in ticks at `TICK_RATE = 4` per real second at 1×.
   `MatchSim.step()` advances exactly one tick. Speed controls (1×, 2×, 4×, instant) only
   change how many ticks the view runs per frame; the sim never knows the speed.
3. **The view interpolates.** Views keep the previous and current tick's positions and lerp
   between them. They read sim state; they never write it.
4. **The sim talks outward through events.** Each tick produces a list of `MatchEvent`s
   (pass, tackle, goal, card, skill fired, Graced, Wretched, tilt changed, ...). The event
   feed, sounds and effects consume these. No signals from `sim/` to the view.
5. **Deterministic.** All randomness goes through one seeded `RandomNumberGenerator` owned
   by the match. Never call `randf()`, `randi()` or `randomize()` inside `sim/`.
   Same seed + same inputs = same match.
6. **Every tunable number lives in data.** If someone might tweak it, it belongs in a `.tres`
   or `balance.tres`, not as a literal in code. Physics-style constants (pitch size, tick
   rate) may be `const`.

## Units

| Thing | Unit |
| --- | --- |
| Pitch | Metres, 105 × 68. Origin at the home goal-line corner; x runs along the length (0–105), y across (0–68) |
| Direction of play | Home attacks +x in the first half; teams swap at halftime |
| Sim time | Ticks. 1 tick = 0.25 real seconds at 1× = 5.625 match seconds. 960 ticks per match |
| Durations in data | Real seconds at 1× (e.g. a shout lasting 20s). Convert with `SimTime.seconds_to_ticks()` |
| Attributes | `int`, 1–100 |
| Favour | `float`, 0–100 (percent) |
| Angles | Radians |
| Teams | `0` = home, `1` = away |
| Players | Stable `int` id for the whole match; never index by array position across ticks |

## Naming

Follows the official GDScript style guide.

| Thing | Style | Example |
| --- | --- | --- |
| Files and folders | snake_case | `match_sim.gd`, `battle_cry.tres` |
| `class_name` | PascalCase | `MatchSim`, `SpeciesData` |
| Functions, variables | snake_case | `pick_pass_target()` |
| Private members | leading underscore | `_rng`, `_update_fatigue()` |
| Constants, enum members | CONSTANT_CASE | `TICK_RATE`, `Role.MAKING_RUN` |
| Enums | PascalCase | `enum Role { SUPPORT, PRESS, HOLD, MAKING_RUN }` |
| Signals | past tense | `match_finished`, `shout_fired` |
| Scene nodes | PascalCase | `Pitch`, `BottomPanel` |
| Resource ids | snake_case, matching the file name | `id = "battle_cry"` in `battle_cry.tres` |

Public functions in `sim/` get a `##` doc comment saying what they do and what they assume.

## Scenes vs scripts

- **Scenes (`.tscn`) are built in the Godot editor by a human.** They carry internal ids and
  break easily when hand-edited.
- Claude writes and edits `.gd` scripts and `.tres` resources. If a task needs a scene change,
  describe the node tree to add rather than editing the `.tscn`.

## Testing

Run matches headlessly — no window needed:

```
godot_console --headless --script res://tests/run_matches.gd -- --seed 42 --matches 200
```

The batch script prints: average goals, goals by matchup type, possession, Graced and Wretch
counts, cards, and how often the underdog wins. **Run a batch after any change to `sim/` or
balance numbers, before committing.**

Tuning targets (from the design doc):

| Matchup | Average goals |
| --- | --- |
| Overall league | ~2.6 |
| Two defensive sides | 1–2 |
| Balanced | 2.5–3 |
| Pace-heavy chaos | 3.5–4.5 |

## Debug

- **F1** toggles the debug overlay: each player's target position, pass lanes considered,
  decision scores, favour, and the current tilt vector.
- The overlay lives in `view/match/` and only reads sim state.

## Git

- **`main` always runs.** Never commit a broken build to `main`.
- **Push at least daily.** The repo must be public for the jam.
- Small commits with a prefix and an imperative message:
  `sim: add pass lane check`, `data: tune goblin pace cap`, `view: interpolate ball`,
  `ui: favour bar on panel cards`, `art:`, `audio:`, `docs:`, `fix:`.
- Commit `.import` and `.uid` files. Never commit `.godot/`.
- Keep assets small; no Git LFS needed for a jam game.

## Scope discipline

Build only what's in the jam scope in the design doc. If time runs short, cut in this order:

1. Whims, and between-match blessings and plagues
2. Three manager races down to one
3. 14 matches down to 7
4. Eight species down to five

**Never cut the Eye, the pupils, the tilt or Wretches** — they are the theme.

Hard checkpoint **Nov 26**: a complete, ugly, playable season loop.
