extends SceneTree
## Tuning aid: where the ball holder is and what they choose, how far forward the ball gets, whether runners
## are ahead, open and picked, and how open the holder's best forward pass option is.
## godot_console --headless --script res://tests/holder_diag.gd -- --seed 42 --matches 200

const ZONE_EDGES: Array[float] = [35.0, 55.0, 70.0, 80.0, 88.0]  # zones: 0-35/35-55/55-70/70-80/80-88/88+
const DEFENSIVE_THIRD_X: float = 35.0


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
	var zone_ticks: Array[int] = [0, 0, 0, 0, 0, 0]
	var choices: Dictionary = {}  # zone -> {choice: count}
	var max_x_sum := 0.0
	var runner_x_sum := 0.0
	var runner_x_samples := 0
	var run_ticks := 0
	var run_ahead_sum := 0.0
	var run_to_target_sum := 0.0
	var run_open_sum := 0.0
	var runner_considered := 0
	var runner_best := 0
	var runner_holder_choices: Dictionary = {}
	var passes_to_runner := 0
	var completes_to_runner := 0
	var line_x_sum := 0.0
	var line_samples := 0
	# Per zone: what the holder sees.
	var pressure_sum: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	var fwd_samples: Array[int] = [0, 0, 0, 0, 0, 0]
	var fwd_open_sum: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	var fwd_score_sum: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	var fwd_progress_sum: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]

	for m in matches:
		var sim := MatchSim.new(seed_base + m, balance)
		var max_x := 0.0
		while not sim.is_finished():
			var restarted := false
			for e in sim.step():
				if e.kind == MatchEvent.Kind.PASS and sim.players[e.data["to"]].is_runner:
					passes_to_runner += 1
				elif e.kind == MatchEvent.Kind.PASS_COMPLETE and sim.players[e.player_id].is_runner:
					completes_to_runner += 1
				elif e.kind == MatchEvent.Kind.KICKOFF:
					restarted = true
			# Skip ticks whose positions no longer match the decision: a goal's kickoff resets everyone, and at
			# halftime the ends have already swapped.
			if restarted or sim.tick == SimTime.HALFTIME_TICK:
				continue
			var d: Dictionary = sim.last_decision
			var targets: Dictionary = d.get("pass_targets", {})
			var top := -INF
			for id: int in targets:
				top = maxf(top, targets[id])

			for p in sim.players:
				if p.on_pitch and p.is_back_line and _frame_x(sim, p.team, sim.ball.position) <= DEFENSIVE_THIRD_X:
					line_x_sum += _frame_x(sim, p.team, p.position)
					line_samples += 1

			var any_run := false
			for p in sim.players:
				if p.role != PlayerState.Role.MAKING_RUN:
					continue
				any_run = true
				run_ticks += 1
				run_ahead_sum += _frame_x(sim, p.team, p.position) - _frame_x(sim, p.team, sim.ball.position)
				run_to_target_sum += p.position.distance_to(p.target)
				run_open_sum += _nearest_opponent(sim, p.team, p.position)
				if targets.has(p.id):
					runner_considered += 1
					if targets[p.id] >= top:
						runner_best += 1

			if d.is_empty():
				continue
			var h := sim.players[d["holder"]]
			var hx := _frame_x(sim, h.team, h.position)
			max_x = maxf(max_x, hx)
			var zone := ZONE_EDGES.size()
			for z in ZONE_EDGES.size():
				if hx < ZONE_EDGES[z]:
					zone = z
					break
			zone_ticks[zone] += 1
			pressure_sum[zone] += _nearest_opponent(sim, h.team, h.position)
			var c: Dictionary = choices.get(zone, {})
			c[d["choice"]] = c.get(d["choice"], 0) + 1
			choices[zone] = c
			if any_run and h.is_runner:
				runner_holder_choices[d["choice"]] = runner_holder_choices.get(d["choice"], 0) + 1
			for p in sim.players:
				if p.on_pitch and p.is_runner and p.team == h.team:
					runner_x_sum += _frame_x(sim, p.team, p.position)
					runner_x_samples += 1

			var best_fwd := -1
			for id: int in targets:
				var t := sim.players[id]
				if _frame_x(sim, t.team, t.position) > hx and (best_fwd < 0 or targets[id] > targets[best_fwd]):
					best_fwd = id
			if best_fwd >= 0:
				var b := sim.players[best_fwd]
				fwd_samples[zone] += 1
				fwd_open_sum[zone] += _nearest_opponent(sim, b.team, b.position)
				fwd_score_sum[zone] += targets[best_fwd]
				fwd_progress_sum[zone] += _frame_x(sim, b.team, b.position) - hx
		max_x_sum += max_x

	var n := float(maxi(matches, 1))
	var runs := float(maxi(run_ticks, 1))
	print("matches: %d  seed: %d" % [matches, seed_base])
	print("holder ticks by zone 0-35/35-55/55-70/70-80/80-88/88+: ", zone_ticks)
	for zone: int in choices:
		print("zone %d choices: %s" % [zone, choices[zone]])
	print("avg holder max x per match: %.1f" % (max_x_sum / n))
	print("avg back-line x (own frame) with the ball in their defensive third: %.1f m" % (
		line_x_sum / maxi(line_samples, 1)))
	print("avg runner x while their team holds the ball: %.1f" % (runner_x_sum / maxi(runner_x_samples, 1)))
	print("runs: %.1f MAKING_RUN player-ticks per match; %.1f m ahead of ball, %.1f m from target, nearest opponent %.1f m" % [
		run_ticks / n, run_ahead_sum / runs, run_to_target_sum / runs, run_open_sum / runs])
	print("runners as pass targets: considered %.0f%% of run ticks, best option %.0f%%; %.1f passes to runners per match (%.1f completed)" % [
		100.0 * runner_considered / runs, 100.0 * runner_best / runs, passes_to_runner / n, completes_to_runner / n])
	print("runner-as-holder choices during runs: ", runner_holder_choices)
	print("what the holder sees, by zone (pressure = nearest opponent to the holder; best forward pass option):")
	for z in zone_ticks.size():
		var ticks := float(maxi(zone_ticks[z], 1))
		var f := float(maxi(fwd_samples[z], 1))
		print("  zone %d: pressure %.1f m | forward option in %.0f%% of decisions: nearest opponent %.1f m, score %.2f, progress %.1f m" % [
			z, pressure_sum[z] / ticks, 100.0 * fwd_samples[z] / ticks, fwd_open_sum[z] / f, fwd_score_sum[z] / f,
			fwd_progress_sum[z] / f])
	quit()


## x of `v` in `team`'s attack frame (own goal line at 0).
func _frame_x(sim: MatchSim, team: int, v: Vector2) -> float:
	return v.x if sim.attack_dir(team) > 0.0 else MatchSim.PITCH_SIZE.x - v.x


func _nearest_opponent(sim: MatchSim, team: int, pos: Vector2) -> float:
	var best := INF
	for q in sim.players:
		if q.on_pitch and q.team != team:
			best = minf(best, q.position.distance_to(pos))
	return best
