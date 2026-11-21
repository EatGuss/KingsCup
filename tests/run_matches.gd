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
	var cooldown := SimTime.seconds_to_ticks(balance.tackle_cooldown_seconds)

	var goals: Array[int] = [0, 0]
	var possession: Array[int] = [0, 0]
	var tackles: Array[int] = [0, 0]
	var tackles_won: Array[int] = [0, 0]
	var shots := 0
	var shot_dist := 0.0
	var passes := 0
	var completes := 0
	var on_target := 0
	var through := 0
	var release_intercepts := 0
	var forward_to_forward := 0
	var longest_chain := 0
	for m in matches:
		var r := _run(seed_base + m, balance, cooldown)
		for t in 2:
			goals[t] += r["score"][t]
			possession[t] += r["possession"][t]
			tackles[t] += r["tackles"][t]
			tackles_won[t] += r["tackles_won"][t]
		shots += r["shots"]
		on_target += r["on_target"]
		through += r["through"]
		shot_dist += r["shot_dist"]
		passes += r["passes"]
		completes += r["completes"]
		release_intercepts += r["release_intercepts"]
		forward_to_forward += r["forward_to_forward"]
		longest_chain = maxi(longest_chain, r["longest_chain"])

	var n := float(maxi(matches, 1))
	var held := float(maxi(possession[0] + possession[1], 1))
	print("matches: %d  seed: %d" % [matches, seed_base])
	print("avg goals: %.2f  (home %.2f, away %.2f)" % [(goals[0] + goals[1]) / n, goals[0] / n, goals[1] / n])
	print("possession: home %.1f%%  away %.1f%%" % [100.0 * possession[0] / held, 100.0 * possession[1] / held])
	print("shots per match: %.1f" % (shots / n))
	print("shot accuracy: on target %.1f%%, goals per shot %.1f%%" % [
		100.0 * on_target / maxi(shots, 1), 100.0 * (goals[0] + goals[1]) / maxi(shots, 1)])
	print("avg shot distance: %.1f m" % (shot_dist / maxi(shots, 1)))
	print("pass completion: %.1f%%  (%.1f passes per match, %.1f through balls)" % [
		100.0 * completes / maxi(passes, 1), passes / n, through / n])
	print("intercepted on release tick: %.1f%%" % (100.0 * release_intercepts / maxi(passes, 1)))
	print("forward-to-forward passes: %.1f%%" % (100.0 * forward_to_forward / maxi(passes, 1)))
	print("longest pass chain: %d (completed passes by one team in one possession)" % longest_chain)
	print("tackles per match: home %.1f attempted, %.1f won | away %.1f attempted, %.1f won" % [
		tackles[0] / n, tackles_won[0] / n, tackles[1] / n, tackles_won[1] / n])

	var first: int = _run(seed_base, balance, cooldown)["hash"]
	var second: int = _run(seed_base, balance, cooldown)["hash"]
	if first == second:
		print("determinism: OK")
	else:
		_fail("seed %d produced two different matches" % seed_base)
	if not _failed:
		print("bench / on-pitch / tackle / role / target / flight / first-touch checks: OK")
	quit(1 if _failed else 0)


func _run(match_seed: int, balance: BalanceData, cooldown: int) -> Dictionary:
	var sim := MatchSim.new(match_seed, balance)
	var bench := {}
	for p in sim.players:
		if not p.on_pitch:
			bench[p.id] = p.position
	var possession: Array[int] = [0, 0]
	var tackles: Array[int] = [0, 0]
	var tackles_won: Array[int] = [0, 0]
	var failed_tackle_tick := {}
	var shots := 0
	var on_target := 0
	var through := 0
	var shot_dist := 0.0
	var passes := 0
	var completes := 0
	var release_intercepts := 0
	var forward_to_forward := 0
	var longest_chain := 0
	var trace: Array = []
	while not sim.is_finished():
		var tacklers := {}
		# First touch: a holder still controlling the ball must neither decide nor move this tick.
		var controlling := -1
		var held_at := Vector2.ZERO
		if sim.ball.holder_id >= 0 and sim.tick < sim.players[sim.ball.holder_id].controlling_until_tick:
			controlling = sim.ball.holder_id
			held_at = sim.players[controlling].position
		var kickoff := false
		var passed := false
		for e in sim.step():
			trace.append_array([e.kind, e.tick, e.player_id])
			_check_ids(sim, e)
			match e.kind:
				MatchEvent.Kind.KICKOFF:
					kickoff = true
				MatchEvent.Kind.INTERCEPT:
					release_intercepts += int(passed)  # one contest per tick, so this is this tick's pass
				MatchEvent.Kind.SHOT:
					shots += 1
					on_target += int(e.data["on_target"])
					shot_dist += e.data["distance"]
				MatchEvent.Kind.PASS:
					passes += 1
					passed = true
					through += int(e.data["through"])
					forward_to_forward += int(sim.players[e.player_id].is_runner and sim.players[e.data["to"]].is_runner)
				MatchEvent.Kind.PASS_COMPLETE:
					completes += 1
				MatchEvent.Kind.TACKLE:
					var team := sim.players[e.player_id].team
					var won: bool = e.data["won"]
					tackles[team] += 1
					tackles_won[team] += int(won)
					if tacklers.has(e.player_id):
						_fail("seed %d tick %d: player %d tackled twice" % [match_seed, e.tick, e.player_id])
					tacklers[e.player_id] = true
					if failed_tackle_tick.has(e.player_id) and e.tick - failed_tackle_tick[e.player_id] <= cooldown:
						_fail("seed %d tick %d: player %d tackled during cooldown" % [match_seed, e.tick, e.player_id])
					if not won:
						failed_tackle_tick[e.player_id] = e.tick
		longest_chain = maxi(longest_chain, maxi(sim.pass_chain(0), sim.pass_chain(1)))
		if controlling >= 0:
			if not sim.last_decision.is_empty() and sim.last_decision["holder"] == controlling:
				_fail("seed %d tick %d: player %d decided during his first touch" % [match_seed, sim.tick - 1, controlling])
			if not kickoff and sim.players[controlling].position != held_at:
				_fail("seed %d tick %d: player %d moved during his first touch" % [match_seed, sim.tick - 1, controlling])
		if sim.ball.holder_id >= 0:
			possession[sim.players[sim.ball.holder_id].team] += 1
			if sim.ball.in_flight:
				_fail("seed %d tick %d: ball held by %d while in flight" % [match_seed, sim.tick, sim.ball.holder_id])
		for id: int in bench:
			if sim.players[id].position != bench[id]:
				_fail("seed %d tick %d: bench player %d moved" % [match_seed, sim.tick, id])
		for p in sim.players:
			if p.role == PlayerState.Role.MAKING_RUN and not (p.on_pitch and p.is_runner):
				_fail("seed %d tick %d: player %d is MAKING_RUN but not a runner" % [match_seed, sim.tick, p.id])
			var t := p.target
			if p.on_pitch and (t.x < 0.0 or t.x > MatchSim.PITCH_SIZE.x or t.y < 0.0 or t.y > MatchSim.PITCH_SIZE.y):
				_fail("seed %d tick %d: player %d target %s is off the pitch" % [match_seed, sim.tick, p.id, t])
	for p in sim.players:
		trace.append(p.position)
	return {
		"score": sim.score,
		"possession": possession,
		"tackles": tackles,
		"tackles_won": tackles_won,
		"shots": shots,
		"on_target": on_target,
		"through": through,
		"shot_dist": shot_dist,
		"passes": passes,
		"completes": completes,
		"release_intercepts": release_intercepts,
		"forward_to_forward": forward_to_forward,
		"longest_chain": longest_chain,
		"hash": trace.hash(),
	}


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
