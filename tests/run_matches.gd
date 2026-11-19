extends SceneTree
## Headless batch of matches. Prints averages and fails (exit code 1) on broken invariants.
## godot_console --headless --script res://tests/run_matches.gd -- --seed 42 --matches 200

const ID_KEYS: Array[String] = ["to", "passer", "receiver", "assist_id"]

var _failed: bool = false


func _init() -> void:
	var seed_base := 42
	var matches := 200
	var args := OS.get_cmdline_user_args()
	for i in args.size() - 1:
		match args[i]:
			"--seed":
				seed_base = args[i + 1].to_int()
			"--matches":
				matches = args[i + 1].to_int()

	var balance := load("res://data/balance.tres") as BalanceData
	if balance == null:
		printerr("FAIL: could not load res://data/balance.tres")
		quit(1)
		return

	var goals: Array[int] = [0, 0]
	var possession: Array[int] = [0, 0]
	var shots := 0
	for m in matches:
		var r := _run(seed_base + m, balance)
		for t in 2:
			goals[t] += r["score"][t]
			possession[t] += r["possession"][t]
		shots += r["shots"]

	var n := float(maxi(matches, 1))
	var held := float(maxi(possession[0] + possession[1], 1))
	print("matches: %d  seed: %d" % [matches, seed_base])
	print("avg goals: %.2f  (home %.2f, away %.2f)" % [(goals[0] + goals[1]) / n, goals[0] / n, goals[1] / n])
	print("possession: home %.1f%%  away %.1f%%" % [100.0 * possession[0] / held, 100.0 * possession[1] / held])
	print("shots per match: %.1f" % (shots / n))

	var first: int = _run(seed_base, balance)["hash"]
	var second: int = _run(seed_base, balance)["hash"]
	if first == second:
		print("determinism: OK")
	else:
		_fail("seed %d produced two different matches" % seed_base)
	if not _failed:
		print("bench / on-pitch checks: OK")
	quit(1 if _failed else 0)


func _run(match_seed: int, balance: BalanceData) -> Dictionary:
	var sim := MatchSim.new(match_seed, balance)
	var bench := {}
	for p in sim.players:
		if not p.on_pitch:
			bench[p.id] = p.position
	var possession: Array[int] = [0, 0]
	var shots := 0
	var trace: Array = []
	while not sim.is_finished():
		for e in sim.step():
			trace.append_array([e.kind, e.tick, e.player_id])
			if e.kind == MatchEvent.Kind.SHOT:
				shots += 1
			_check_ids(sim, e)
		if sim.ball.holder_id >= 0:
			possession[sim.players[sim.ball.holder_id].team] += 1
		for id: int in bench:
			if sim.players[id].position != bench[id]:
				_fail("seed %d tick %d: bench player %d moved" % [match_seed, sim.tick, id])
	for p in sim.players:
		trace.append(p.position)
	return {"score": sim.score, "possession": possession, "shots": shots, "hash": trace.hash()}


func _check_ids(sim: MatchSim, e: MatchEvent) -> void:
	var ids: Array = [e.player_id]
	for key in ID_KEYS:
		if e.data.has(key):
			ids.append(e.data[key])
	for id: int in ids:
		if id >= 0 and not sim.players[id].on_pitch:
			_fail("tick %d: event %s names off-pitch player %d" % [e.tick, MatchEvent.Kind.keys()[e.kind], id])


func _fail(message: String) -> void:
	if not _failed:
		printerr("FAIL: " + message)
	_failed = true
