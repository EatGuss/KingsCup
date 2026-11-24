class_name ShoutAI
extends RefCounted
## Dumb manager AI: saves for the most expensive shout that is ready (off cooldown, finisher unspent) and fires it as
## soon as hype covers it. Deterministic, no RNG; it only reads the sim and calls fire_shout(), like the player.


## Call once per tick, before sim.step(), for each team the AI manages.
static func act(sim: MatchSim, team: int) -> void:
	var list := sim.shouts(team)
	var pick := -1
	for slot in list.size():
		if sim.shout_ready(team, slot) and (pick < 0 or list[slot].hype_cost > list[pick].hype_cost):
			pick = slot
	if pick >= 0:
		sim.fire_shout(team, pick)  # refuses, changing nothing, until hype covers the cost
