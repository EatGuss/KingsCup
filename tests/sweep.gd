extends SceneTree
## Balance sweep: runs a batch for each value of one BalanceData field and prints a row per value.
## Works on a copy of balance.tres and never writes it.
## godot_console --headless --script res://tests/sweep.gd -- --param through_ball_lead --values 4,8,12,16 --seed 42 --matches 100
## Optional --set a=1,b=2 overrides other fields for every row (e.g. a control row with two fields at 0).


func _init() -> void:
	var param := ""
	var values := PackedStringArray()
	var overrides := PackedStringArray()
	var seed_base := 42
	var matches := 100
	var args := OS.get_cmdline_user_args()
	for i in args.size() - 1:
		match args[i]:
			"--param":
				param = args[i + 1]
			"--values":
				values = args[i + 1].split(",", false)
			"--set":
				overrides = args[i + 1].split(",", false)
			"--seed":
				seed_base = args[i + 1].to_int()
			"--matches":
				matches = args[i + 1].to_int()

	var base := load("res://data/balance.tres") as BalanceData
	if base == null or param.is_empty() or values.is_empty() or not (param in base):
		printerr("FAIL: need --param <BalanceData field> --values a,b,c (got param '%s')" % param)
		quit(1)
		return
	for pair in overrides:
		var kv := pair.split("=")
		if kv.size() != 2 or not (kv[0] in base):
			printerr("FAIL: --set needs field=value pairs of BalanceData fields (got '%s')" % pair)
			quit(1)
			return
		_set_field(base, kv[0], kv[1])

	print("sweep %s  seed %d  %d matches per value%s" % [
		param, seed_base, matches, "  set " + ",".join(overrides) if overrides.size() > 0 else ""])
	print("%-12s %7s %7s %11s %11s %16s %6s %8s %6s %8s %8s %8s %13s %6s" % [
		"value", "goals", "shots", "goals/shot", "completion", "tackles won/team", "fouls", "yellows", "reds", "wretches",
		"redeemed", "redeem%", "pupil goals%", "5-0%"])
	for text in values:
		var balance := base.duplicate() as BalanceData
		_set_field(balance, param, text)
		var goals := 0
		var shots := 0
		var passes := 0
		var completes := 0
		var tackles_won := 0
		var fouls := 0
		var yellows := 0
		var reds := 0
		var wretches := 0
		var redeemed := 0
		var pupil_goals := 0  # goals by the team with more pupils at the time
		var one_sided_ticks := 0  # one team holds all pupil_count pupils
		var ticks := 0
		for m in matches:
			var sim := MatchSim.new(seed_base + m, balance)
			while not sim.is_finished():
				var events := sim.step()
				ticks += 1
				if sim.pupils_on(0) == balance.pupil_count or sim.pupils_on(1) == balance.pupil_count:
					one_sided_ticks += 1
				for e in events:
					match e.kind:
						MatchEvent.Kind.GOAL:
							var t := sim.players[e.player_id].team
							pupil_goals += int(sim.pupils_on(t) > sim.pupils_on(1 - t))
						MatchEvent.Kind.SHOT:
							shots += 1
						MatchEvent.Kind.PASS:
							passes += 1
						MatchEvent.Kind.PASS_COMPLETE:
							completes += 1
						MatchEvent.Kind.TACKLE:
							tackles_won += int(e.data["won"])
						MatchEvent.Kind.FOUL:
							fouls += 1
						MatchEvent.Kind.CARD:
							yellows += int(e.data["color"] == "yellow")
							reds += int(e.data["color"] == "red")
						MatchEvent.Kind.WRETCHED:
							wretches += 1
						MatchEvent.Kind.REDEEMED:
							redeemed += 1
			goals += sim.score[0] + sim.score[1]
		var n := float(maxi(matches, 1))
		print("%-12s %7.2f %7.1f %10.1f%% %10.1f%% %16.1f %6.1f %8.2f %6.2f %8.2f %8.2f %7.0f%% %12.1f%% %5.1f%%" % [
			text, goals / n, shots / n, 100.0 * goals / maxi(shots, 1), 100.0 * completes / maxi(passes, 1),
			tackles_won / n / 2.0, fouls / n, yellows / n, reds / n, wretches / n, redeemed / n,
			100.0 * redeemed / maxi(wretches, 1), 100.0 * pupil_goals / maxi(goals, 1),
			100.0 * one_sided_ticks / maxi(ticks, 1)])
	quit()


## Sets BalanceData field `name` from command-line text, as an int or a float to match the field.
func _set_field(balance: BalanceData, name: String, text: String) -> void:
	balance.set(name, text.to_int() if balance.get(name) is int else text.to_float())
