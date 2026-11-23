extends SceneTree
## Headless batch of matches. Prints averages and fails (exit code 1) on broken invariants.
## godot_console --headless --script res://tests/run_matches.gd -- --seed 42 --matches 200

const ID_KEYS: Array[String] = ["to", "passer", "receiver", "assist_id", "victim"]
## Tolerance when checking the sim's favour tally against the players' actual favour change.
const TALLY_EPSILON: float = 0.001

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
	var sources := MatchSim.FavourSource.size()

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
	var fouls := 0
	var yellows := 0
	var reds := 0
	var wretches := 0
	var redemptions := 0
	var wretch_parts: Array[int] = [0, 0, 0, 0, 0]  # by PlayerState.WretchPart
	var graced_ticks: Array[int] = [0, 0]
	var locked := 0
	var abs_tilt := 0.0
	var one_sided := 0
	var ticks := 0
	var pupil_goals := 0
	var even_goals := 0
	var ft_avg: Array[float] = [0.0, 0.0]
	var ft_min: Array[float] = [0.0, 0.0]
	var ft_lowest: Array[float] = [INF, INF]
	var eye: Array[float] = [0.0, 0.0]
	var gained := PackedFloat64Array()  # [team * sources + source], summed over matches
	var lost := PackedFloat64Array()
	var skipped := PackedFloat64Array()
	gained.resize(2 * sources)
	lost.resize(2 * sources)
	skipped.resize(2 * sources)
	for m in matches:
		var r := _run(seed_base + m, balance, cooldown)
		for t in 2:
			goals[t] += r["score"][t]
			possession[t] += r["possession"][t]
			tackles[t] += r["tackles"][t]
			tackles_won[t] += r["tackles_won"][t]
			ft_avg[t] += r["ft_avg"][t]
			ft_min[t] += r["ft_min"][t]
			ft_lowest[t] = minf(ft_lowest[t], r["ft_min"][t])
			eye[t] += r["eye"][t]
			graced_ticks[t] += r["graced_ticks"][t]
			for s in sources:
				gained[t * sources + s] += r["gained"][t][s]
				lost[t * sources + s] += r["lost"][t][s]
				skipped[t * sources + s] += r["skipped"][t][s]
		shots += r["shots"]
		on_target += r["on_target"]
		through += r["through"]
		shot_dist += r["shot_dist"]
		passes += r["passes"]
		completes += r["completes"]
		release_intercepts += r["release_intercepts"]
		forward_to_forward += r["forward_to_forward"]
		longest_chain = maxi(longest_chain, r["longest_chain"])
		fouls += r["fouls"]
		yellows += r["yellows"]
		reds += r["reds"]
		wretches += r["wretches"]
		redemptions += r["redemptions"]
		for part in wretch_parts.size():
			wretch_parts[part] += r["wretch_parts"][part]
		locked += r["locked"]
		abs_tilt += r["abs_tilt"]
		one_sided += r["one_sided"]
		ticks += r["ticks"]
		pupil_goals += r["pupil_goals"]
		even_goals += r["even_goals"]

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
	print("fouls per match: %.2f  yellows %.2f  reds %.2f" % [fouls / n, yellows / n, reds / n])
	print("wretches per match: %.2f  redemptions %.2f (%.0f%% of Wretches)" % [
		wretches / n, redemptions / n, 100.0 * redemptions / maxi(wretches, 1)])
	print("wretches by part per match: head %.2f, torso %.2f, arms %.2f, legs %.2f" % [
		wretch_parts[1] / n, wretch_parts[2] / n, wretch_parts[3] / n, wretch_parts[4] / n])
	var all_goals := maxi(goals[0] + goals[1], 1)
	var tick_count := float(maxi(ticks, 1))
	print("pupils: %.2f locked per tick | graced player-ticks per match: home %.0f (%.1f%%), away %.0f" % [
		locked / tick_count, graced_ticks[0] / n, 100.0 * graced_ticks[0] / maxi(graced_ticks[0] + graced_ticks[1], 1),
		graced_ticks[1] / n])
	print("tilt: average |tilt| %.2f | one team holds all %d pupils %.1f%% of ticks" % [
		abs_tilt / tick_count, balance.pupil_count, 100.0 * one_sided / tick_count])
	print("goals by the team with more pupils: %.1f%%  (at an even split %.1f%%)" % [
		100.0 * pupil_goals / all_goals, 100.0 * even_goals / all_goals])
	print("favour at full time (on-pitch): home avg %.1f, min %.1f (lowest %.1f) | away avg %.1f, min %.1f (lowest %.1f)"
			% [ft_avg[0] / n, ft_min[0] / n, ft_lowest[0], ft_avg[1] / n, ft_min[1] / n, ft_lowest[1]])
	print("eye standing (avg on-pitch team favour over the match): home %.1f  away %.1f" % [eye[0] / n, eye[1] / n])
	print("favour per match by source (gained / lost / skipped for Wretches):")
	print("  %-12s %25s %25s" % ["", "home", "away"])
	const ROW := "  %-12s %+7.1f / %6.1f / %6.1f  %+7.1f / %6.1f / %6.1f"
	var totals: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	for s in sources:
		var row := []
		for t in 2:
			var i := t * sources + s
			row.append_array([gained[i] / n, lost[i] / n, skipped[i] / n])
			totals[3 * t] += gained[i] / n
			totals[3 * t + 1] += lost[i] / n
			totals[3 * t + 2] += skipped[i] / n
		print(ROW % ([MatchSim.FavourSource.keys()[s].to_lower()] + row))
	print(ROW % (["total"] + totals))

	var first: int = _run(seed_base, balance, cooldown)["hash"]
	var second: int = _run(seed_base, balance, cooldown)["hash"]
	if first == second:
		print("determinism: OK")
	else:
		_fail("seed %d produced two different matches" % seed_base)
	if not _failed:
		print("bench / on-pitch / tackle / role / target / flight / first-touch / favour / sent-off / pupil / tilt checks: OK")
	quit(1 if _failed else 0)


func _run(match_seed: int, balance: BalanceData, cooldown: int) -> Dictionary:
	var sim := MatchSim.new(match_seed, balance)
	var bench := {}  # id -> parked position; sent-off players join when they get their red
	for p in sim.players:
		if not p.on_pitch:
			bench[p.id] = p.position
	var sent_off := {}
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
	var fouls := 0
	var yellows := 0
	var reds := 0
	var wretches := 0
	var redemptions := 0
	var wretch_parts: Array[int] = [0, 0, 0, 0, 0]
	var graced_ticks: Array[int] = [0, 0]
	var locked := 0
	var abs_tilt := 0.0
	var one_sided := 0
	var pupil_goals := 0
	var even_goals := 0
	var eye_sum: Array[float] = [0.0, 0.0]
	var ticks := 0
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
		var events := sim.step()
		ticks += 1
		# Events up to and including a player's red may name him, though he's off the pitch once the tick ends.
		var red_now := {}
		for e in events:
			if e.kind == MatchEvent.Kind.CARD and e.data["color"] == "red":
				red_now[e.player_id] = true
		for e in events:
			trace.append_array([e.kind, e.tick, e.player_id])
			_check_ids(sim, e, sent_off, red_now)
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
				MatchEvent.Kind.FOUL:
					fouls += 1
				MatchEvent.Kind.CARD:
					if e.data["color"] == "red":
						reds += 1
						sent_off[e.player_id] = true
					else:
						yellows += 1
				MatchEvent.Kind.WRETCHED:
					wretches += 1
					wretch_parts[e.data["part"]] += 1
				MatchEvent.Kind.REDEEMED:
					redemptions += 1
				MatchEvent.Kind.GOAL:
					# Grace only changes at a retarget, a Wretch or a red, so the split after the step is the goal's.
					var team := sim.players[e.player_id].team
					pupil_goals += int(sim.pupils_on(team) > sim.pupils_on(1 - team))
					even_goals += int(sim.pupils_on(team) == sim.pupils_on(1 - team))
		for id: int in red_now:
			bench[id] = sim.players[id].position  # from now on he must stay put, like the bench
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
			if not sim.players[sim.ball.holder_id].on_pitch:
				_fail("seed %d tick %d: ball held by off-pitch player %d" % [match_seed, sim.tick, sim.ball.holder_id])
		for id: int in bench:
			if sim.players[id].position != bench[id]:
				_fail("seed %d tick %d: bench or sent-off player %d moved" % [match_seed, sim.tick, id])
		for p in sim.players:
			if p.role == PlayerState.Role.MAKING_RUN and not (p.on_pitch and p.is_runner):
				_fail("seed %d tick %d: player %d is MAKING_RUN but not a runner" % [match_seed, sim.tick, p.id])
			var t := p.target
			if p.on_pitch and (t.x < 0.0 or t.x > MatchSim.PITCH_SIZE.x or t.y < 0.0 or t.y > MatchSim.PITCH_SIZE.y):
				_fail("seed %d tick %d: player %d target %s is off the pitch" % [match_seed, sim.tick, p.id, t])
			if p.favour < 0.0 or p.favour > 100.0:
				_fail("seed %d tick %d: player %d favour %.2f is outside 0-100" % [match_seed, sim.tick, p.id, p.favour])
			if p.on_pitch and ((p.favour <= balance.wretch_threshold and not p.is_wretch)
					or (p.is_wretch and p.favour >= balance.redeem_threshold)):
				_fail("seed %d tick %d: player %d favour %.2f but is_wretch %s" % [
					match_seed, sim.tick, p.id, p.favour, p.is_wretch])
			if p.is_graced and (not p.on_pitch or p.is_wretch):
				_fail("seed %d tick %d: player %d is Graced but off the pitch or a Wretch" % [match_seed, sim.tick, p.id])
		var graced: Array[int] = [0, 0]
		for p in sim.players:
			graced[p.team] += int(p.is_graced)
		for t in 2:
			eye_sum[t] += _team_favour(sim, t)["avg"]
			graced_ticks[t] += graced[t]
			if sim.pupils_on(t) != graced[t]:
				_fail("seed %d tick %d: pupils_on(%d) is %d but %d players are Graced" % [
					match_seed, sim.tick, t, sim.pupils_on(t), graced[t]])
		if graced[0] + graced[1] > balance.pupil_count:
			_fail("seed %d tick %d: %d players Graced, more than %d pupils" % [
				match_seed, sim.tick, graced[0] + graced[1], balance.pupil_count])
		if absf(sim.tilt) > balance.pupil_count:
			_fail("seed %d tick %d: tilt %.3f beyond %d" % [match_seed, sim.tick, sim.tilt, balance.pupil_count])
		locked += graced[0] + graced[1]
		abs_tilt += absf(sim.tilt)
		one_sided += int(graced[0] == balance.pupil_count or graced[1] == balance.pupil_count)

	var ft_avg: Array[float] = [0.0, 0.0]
	var ft_min: Array[float] = [0.0, 0.0]
	var eye: Array[float] = [0.0, 0.0]
	for t in 2:
		var f := _team_favour(sim, t)
		ft_avg[t] = f["avg"]
		ft_min[t] = f["min"]
		eye[t] = eye_sum[t] / maxi(ticks, 1)
		# The sim's per-source tally must add up to how far its players' favour actually moved.
		var tally := 0.0
		for s in MatchSim.FavourSource.size():
			tally += sim.favour_gained[t][s] + sim.favour_lost[t][s]
		var moved := 0.0
		for p in sim.players:
			if p.team == t:
				moved += p.favour - PlayerState.FAVOUR_NEUTRAL
		if absf(tally - moved) > TALLY_EPSILON:
			_fail("seed %d team %d: favour tally %.3f doesn't match favour change %.3f" % [match_seed, t, tally, moved])
	for p in sim.players:
		trace.append(p.position)
		trace.append(p.favour)
	trace.append(sim.tilt)
	return {
		"wretch_parts": wretch_parts,
		"graced_ticks": graced_ticks,
		"locked": locked,
		"abs_tilt": abs_tilt,
		"one_sided": one_sided,
		"ticks": ticks,
		"pupil_goals": pupil_goals,
		"even_goals": even_goals,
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
		"fouls": fouls,
		"yellows": yellows,
		"reds": reds,
		"wretches": wretches,
		"redemptions": redemptions,
		"ft_avg": ft_avg,
		"ft_min": ft_min,
		"eye": eye,
		"gained": sim.favour_gained,
		"lost": sim.favour_lost,
		"skipped": sim.favour_skipped,
		"hash": trace.hash(),
	}


## Average and lowest favour among `team`'s on-pitch players right now.
func _team_favour(sim: MatchSim, team: int) -> Dictionary:
	var total := 0.0
	var lowest := INF
	var count := 0
	for p in sim.players:
		if p.on_pitch and p.team == team:
			total += p.favour
			lowest = minf(lowest, p.favour)
			count += 1
	return {"avg": total / maxi(count, 1), "min": lowest}


## Every player an event names must be on the pitch, except a player sent off this tick (up to his red), and
## nothing may name a player after his red.
func _check_ids(sim: MatchSim, e: MatchEvent, sent_off: Dictionary, red_now: Dictionary) -> void:
	var ids: Array = [e.player_id]
	for key in ID_KEYS:
		if e.data.has(key):
			ids.append(e.data[key])
	for id: int in ids:
		if id < 0:
			continue
		if sent_off.has(id):
			_fail("tick %d: event %s names player %d after his red" % [e.tick, MatchEvent.Kind.keys()[e.kind], id])
		elif not sim.players[id].on_pitch and not red_now.has(id):
			_fail("tick %d: event %s names off-pitch player %d" % [e.tick, MatchEvent.Kind.keys()[e.kind], id])


func _fail(message: String) -> void:
	if not _failed:
		printerr("FAIL: " + message)
	_failed = true
