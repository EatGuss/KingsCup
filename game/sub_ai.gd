class_name SubAI
extends RefCounted
## Batch-only substitution policy built to reach every cap, not to play well: one substitution in the first in-play
## window, one in the free halftime window, one in the second window, and three attempts in the third, the last of which
## subs_per_match must refuse. Deterministic, no RNG, stateless (each stage reads the sim); like the player it only
## goes through queue_substitution().

const W1_TICK: int = 200
const W2_TICK: int = 650
const W3_TICK: int = 800


## Call once per tick, before sim.step(), for each team. Returns how many attempts the sim refused.
static func act(sim: MatchSim, team: int) -> int:
	if not sim.dead_ball or not sim.queued_substitutions(team).is_empty():
		return 0
	var made := sim.subs_made(team)
	var windows := sim.windows_used(team)
	var attempts := 0
	if sim.in_halftime_window():
		attempts = 1 if made == 1 else 0
	elif not sim.is_second_half():
		attempts = 1 if sim.tick >= W1_TICK and made == 0 and windows == 0 else 0
	elif sim.tick >= W3_TICK and windows == 2 and made == 3:
		attempts = 3  # the third must be refused: 3 made + 2 queued is subs_per_match
	elif sim.tick >= W2_TICK and windows == 1 and made == 2:
		attempts = 1
	var refused := 0
	for i in attempts:
		var pair := _pick(sim, team)
		if not pair.is_empty() and not sim.queue_substitution(team, pair[0], pair[1]):
			refused += 1
	return refused


## [out, in]: the lowest-favour outfield player on the pitch (ties to the lower id) not already queued, and the first
## eligible bench player of his line, else the first eligible outfield one. [] if there's none.
static func _pick(sim: MatchSim, team: int) -> Array:
	var queued := {}
	for q: Dictionary in sim.queued_substitutions(team):
		queued[q["out"]] = true
		queued[q["in"]] = true
	var out: PlayerState = null
	for p in sim.players:
		if p.team == team and p.on_pitch and not p.is_keeper and not queued.has(p.id):
			if out == null or p.favour < out.favour:
				out = p
	if out == null:
		return []
	var fallback := -1
	for p in sim.players:
		if p.team != team or p.on_pitch or p.is_sent_off or p.is_subbed_off or p.is_keeper or queued.has(p.id):
			continue
		if p.is_back_line == out.is_back_line and p.is_midfield == out.is_midfield and p.is_runner == out.is_runner:
			return [out.id, p.id]
		if fallback < 0:
			fallback = p.id
	return [] if fallback < 0 else [out.id, fallback]
