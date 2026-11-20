extends SceneTree
## Tuning aid: events per match and where shots come from, over a fixed set of seeds.
## godot_console --headless --script res://tests/diag_shots.gd

const MATCHES: int = 20
const SEED_BASE: int = 1000


func _init() -> void:
	var balance := load("res://data/balance.tres") as BalanceData
	var counts: Dictionary = {}
	var shots: int = 0
	var on_target: int = 0
	var shot_dist: float = 0.0
	var buckets: Array[int] = [0, 0, 0, 0]  # <10, 10-18, 18-24, 24+ m
	for m in MATCHES:
		var sim := MatchSim.new(SEED_BASE + m, balance)
		while not sim.is_finished():
			for e in sim.step():
				var kind: String = MatchEvent.Kind.keys()[e.kind]
				counts[kind] = counts.get(kind, 0) + 1
				if e.kind == MatchEvent.Kind.SHOT:
					var d: float = e.data["distance"]
					shots += 1
					shot_dist += d
					on_target += int(e.data["on_target"])
					buckets[0 if d < 10.0 else (1 if d < 18.0 else (2 if d < 24.0 else 3))] += 1
	for kind: String in counts:
		print("%s per match: %.1f" % [kind, counts[kind] / float(MATCHES)])
	var s := float(maxi(shots, 1))
	print("avg shot distance: %.1f  on-target: %.0f%%" % [shot_dist / s, 100.0 * on_target / s])
	print("shot distance buckets <10 / 10-18 / 18-24 / 24+: ", buckets)
	quit()
