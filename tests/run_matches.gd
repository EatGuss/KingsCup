extends SceneTree
## Headless batch of matches. Prints averages and fails (exit code 1) on broken invariants.
## godot_console --headless --script res://tests/run_matches.gd -- --seed 42 --matches 200
## Match m is a mirror match: both sides get manager RACES[m % 3], and ShoutAI fires both sides' shouts; SubAI makes
## both sides' substitutions unless --subs off.

const RACES: Array[String] = ["orc", "elf", "dwarf"]
const ID_KEYS: Array[String] = ["to", "passer", "receiver", "assist_id", "victim"]
## Tolerance when checking the sim's favour tally against the players' actual favour change.
const TALLY_EPSILON: float = 0.001
## Events that need the ball in play: none while it's dead, and only the shot's own outcome while a shot flies.
const PLAY_KINDS: Array[int] = [
	MatchEvent.Kind.PASS, MatchEvent.Kind.SHOT, MatchEvent.Kind.TACKLE, MatchEvent.Kind.FOUL,
	MatchEvent.Kind.PASS_COMPLETE, MatchEvent.Kind.INTERCEPT, MatchEvent.Kind.LOOSE_BALL_WON, MatchEvent.Kind.GOAL,
]

var _failed: bool = false
## --subs off: no SubAI and no substitution output, so the batch prints exactly what it did before substitutions.
var _subs: bool = true
## --squads off: identical average players, as before generated squads. On (the default), match m pits the league's
## generated squads (seed --seed) against each other, cycling through all 56 home-and-away pairings.
var _squads: bool = true
var _club_squads: Array[Array] = []
var _seed_base: int = 0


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
			"--subs":
				_subs = args[i + 1] != "off"
			"--squads":
				_squads = args[i + 1] != "off"

	var balance := load("res://data/balance.tres") as BalanceData
	if balance == null:
		printerr("FAIL: could not load res://data/balance.tres")
		quit(1)
		return
	var cooldown := SimTime.seconds_to_ticks(balance.tackle_cooldown_seconds)
	var sources := MatchSim.FavourSource.size()
	_seed_base = seed_base
	if _squads:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_base
		_club_squads = SquadGen.generate(Season.load_clubs(), SquadGen.load_species(), balance, rng)
	var managers: Array[ManagerData] = []
	for race in RACES:
		managers.append(load("res://data/managers/%s.tres" % race) as ManagerData)
	var hype_earned: Array[float] = [0.0, 0.0, 0.0, 0.0]  # [team * 2 + half]
	var hype_spent: Array[int] = [0, 0]
	var shout_ticks := 0
	var fired := {}  # shout id -> times fired
	var race_matches: Array[int] = [0, 0, 0]
	var race_goals: Array[int] = [0, 0, 0]
	var race_shots: Array[int] = [0, 0, 0]
	var subs := 0
	var sub_windows := 0
	var ht_subs := 0
	var sub_refusals := 0
	var off_favour := 0.0
	# Team-matches that reached each cap or path, out of 2 * matches.
	var reached_subs := 0
	var reached_windows := 0
	var used_halftime := 0
	var had_refusal := 0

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
	var restarts: Array[int] = [0, 0, 0, 0, 0, 0]  # by MatchSim.RestartKind
	var dead_ticks := 0
	var set_piece_holds := 0
	var ko_live := 0
	var ko_choice := {"pass": 0, "dribble": 0, "shoot": 0, "hold": 0}
	var ko_to_support := 0
	var stoppage: Array[int] = [0, 0]  # ticks past the whistle, by half
	var capped: Array[int] = [0, 0]  # halves that ran the full max_stoppage_seconds
	var max_stoppage := SimTime.seconds_to_ticks(balance.max_stoppage_seconds)
	var gained := PackedFloat64Array()  # [team * sources + source], summed over matches
	var lost := PackedFloat64Array()
	var skipped := PackedFloat64Array()
	gained.resize(2 * sources)
	lost.resize(2 * sources)
	skipped.resize(2 * sources)
	for m in matches:
		var race := m % RACES.size()
		var r := _run(seed_base + m, balance, cooldown, managers[race])
		race_matches[race] += 1
		race_goals[race] += r["score"][0] + r["score"][1]
		race_shots[race] += r["shots"]
		shout_ticks += r["shout_ticks"]
		for id: String in r["fired"]:
			fired[id] = fired.get(id, 0) + r["fired"][id]
		off_favour += r["off_favour"]
		for t in 2:
			subs += r["subs"][t]
			sub_windows += r["sub_windows"][t]
			ht_subs += r["ht_subs"][t]
			sub_refusals += r["sub_refusals"][t]
			reached_subs += int(r["subs"][t] >= balance.subs_per_match)
			reached_windows += int(r["sub_windows"][t] >= balance.sub_windows)
			used_halftime += int(r["ht_subs"][t] > 0)
			had_refusal += int(r["sub_refusals"][t] > 0)
			hype_spent[t] += r["hype_spent"][t]
			for h in 2:
				hype_earned[t * 2 + h] += r["hype_earned"][t][h]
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
		for k in restarts.size():
			restarts[k] += r["restarts"][k]
		dead_ticks += r["dead_ticks"]
		set_piece_holds += r["set_piece_holds"]
		ko_live += r["ko_live"]
		ko_to_support += r["ko_to_support"]
		for choice: String in ko_choice:
			ko_choice[choice] += r["ko_choice"][choice]
		for h in 2:
			stoppage[h] += r["stoppage"][h]
			capped[h] += int(r["stoppage"][h] >= max_stoppage)

	var n := float(maxi(matches, 1))
	var held := float(maxi(possession[0] + possession[1], 1))
	print("matches: %d  seed: %d" % [matches, seed_base])
	if _squads:
		print("squads: the league's generated squads (seed %d), all 56 home-and-away pairings in turn" % seed_base)
	print("avg goals: %.2f  (home %.2f, away %.2f)" % [(goals[0] + goals[1]) / n, goals[0] / n, goals[1] / n])
	print("possession: home %.1f%%  away %.1f%%" % [100.0 * possession[0] / held, 100.0 * possession[1] / held])
	print("shots per match: %.1f" % (shots / n))
	print("shot accuracy: on target %.1f%%, goals per shot %.1f%%" % [
		100.0 * on_target / maxi(shots, 1), 100.0 * (goals[0] + goals[1]) / maxi(shots, 1)])
	print("avg shot distance: %.1f m" % (shot_dist / maxi(shots, 1)))
	var live := float(maxi(ticks - dead_ticks, 1))
	print("ball dead: %.1f%% of ticks | per 100 live ticks: goals %.3f, shots %.3f" % [
		100.0 * dead_ticks / maxi(ticks, 1), 100.0 * (goals[0] + goals[1]) / live, 100.0 * shots / live])
	print("restarts per match: kick-off %.2f, throw-in %.2f, goal kick %.2f, corner %.2f, free kick %.2f" % [
		restarts[MatchSim.RestartKind.KICKOFF] / n, restarts[MatchSim.RestartKind.THROW_IN] / n,
		restarts[MatchSim.RestartKind.GOAL_KICK] / n, restarts[MatchSim.RestartKind.CORNER] / n,
		restarts[MatchSim.RestartKind.FREE_KICK] / n])
	print("throw-ins, corners and kick-offs held at go-live for want of a legal option: %d" % set_piece_holds)
	print("match length: avg %.1f ticks (regulation %d) | stoppage avg %.2f s / %.2f s, capped %.1f%% / %.1f%% (1st / 2nd half)"
			% [ticks / n, SimTime.TICKS_PER_MATCH, stoppage[0] / n / SimTime.TICK_RATE, stoppage[1] / n / SimTime.TICK_RATE,
			100.0 * capped[0] / n, 100.0 * capped[1] / n])
	print("hype earned per match: home %.1f / %.1f, away %.1f / %.1f (1st / 2nd half) | spent: home %.1f, away %.1f" % [
		hype_earned[0] / n, hype_earned[1] / n, hype_earned[2] / n, hype_earned[3] / n, hype_spent[0] / n,
		hype_spent[1] / n])
	print("at least one shout active: %.1f%% of ticks" % (100.0 * shout_ticks / maxi(ticks, 1)))
	if _subs:
		print("substitutions per match: %.2f (%.2f at halftime) | in-play windows %.2f | refused attempts %.2f | avg favour coming off %.1f"
				% [subs / n, ht_subs / n, sub_windows / n, sub_refusals / n, off_favour / maxi(subs, 1)])
		print("substitution coverage (of %d team-matches): %d reached %d subs, %d used %d windows, %d used halftime, %d refused"
				% [2 * matches, reached_subs, balance.subs_per_match, reached_windows, balance.sub_windows, used_halftime,
				had_refusal])
		if matches > 0 and (reached_subs == 0 or reached_windows == 0 or used_halftime == 0 or had_refusal == 0):
			_fail("the batch never reached a substitution cap or path (see the coverage line)")
	var by_race := []
	for race in RACES.size():
		var sides := float(maxi(2 * race_matches[race], 1))
		var row := "%s (%d matches): goals %.2f, shots %.1f | per side:" % [
			RACES[race], race_matches[race], race_goals[race] / float(maxi(race_matches[race], 1)),
			race_shots[race] / float(maxi(race_matches[race], 1))]
		for s in managers[race].shouts:
			row += " %s %.2f" % [s.id, fired.get(s.id, 0) / sides]
		by_race.append(row)
	print("mirror matches by race, shouts fired per side per match:")
	for row: String in by_race:
		print("  " + row)
	var ko := float(maxi(ko_live, 1))
	print("kick-offs: first pass to the support player %.1f%% | taker's go-live choice: pass %.1f%%, dribble %.1f%%, shoot %.1f%%, hold %.1f%%"
			% [100.0 * ko_to_support / ko, 100.0 * ko_choice["pass"] / ko, 100.0 * ko_choice["dribble"] / ko,
			100.0 * ko_choice["shoot"] / ko, 100.0 * ko_choice["hold"] / ko])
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

	var first: int = _run(seed_base, balance, cooldown, managers[0])["hash"]
	var second: int = _run(seed_base, balance, cooldown, managers[0])["hash"]
	if first == second:
		print("determinism: OK")
	else:
		_fail("seed %d produced two different matches" % seed_base)
	if not _failed:
		print("bench / on-pitch / tackle / role / target / flight / first-touch / favour / sent-off / pupil / tilt checks: OK")
		print("dead-ball / restart-taker / set-piece / shot-outcome / ball-in-play checks: OK")
		print("hype range / halftime reset / shout legality / buff bound / shout end checks: OK")
		if _subs:  # with --subs off the output matches the batches from before substitutions
			print("eleven-a-side / sub caps / sub at dead ball / no return / entry favour / no red sub / sub refusal checks: OK")
	quit(1 if _failed else 0)


func _run(match_seed: int, balance: BalanceData, cooldown: int, manager: ManagerData) -> Dictionary:
	var mirror: Array[ManagerData] = [manager, manager]
	var sim := MatchSim.new(match_seed, balance, mirror)
	if _squads:
		var m := match_seed - _seed_base
		var home := m % _club_squads.size()
		var away := (home + 1 + (m / _club_squads.size()) % (_club_squads.size() - 1)) % _club_squads.size()
		SquadGen.apply(sim, _club_squads[home], _club_squads[away])
	var slot_of := {}  # shout id -> loadout slot
	for slot in manager.shouts.size():
		slot_of[manager.shouts[slot].id] = slot
	# The test's own shout bookkeeping, indexed team * SHOUT_SLOTS + slot: last tick fired (-1 never), fired this half.
	var last_fired: Array[int] = []
	var fired_this_half: Array[bool] = []
	last_fired.resize(2 * MatchSim.SHOUT_SLOTS)
	last_fired.fill(-1)
	fired_this_half.resize(2 * MatchSim.SHOUT_SLOTS)
	var shout_ends := {}  # "team:id" -> ticks its running shouts must end on, oldest first
	var fired := {}  # shout id -> times fired
	var hype_spent: Array[int] = [0, 0]
	var shout_ticks := 0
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
	var restarts: Array[int] = [0, 0, 0, 0, 0, 0]  # by MatchSim.RestartKind
	var dead_ticks := 0
	var set_piece_holds := 0
	# The restart the ball is waiting for: its taker, team and kind, from its KICKOFF or RESTART event.
	var pending_taker := -1
	var pending_team := -1
	var pending_kind: int = MatchSim.RestartKind.NONE
	# The shot in flight: the shooting team (-1 if none) and what its rolls said ("goal", "saved" or "wide").
	var shot_team := -1
	var shot_outcome := ""
	# Kickoffs gone live, the taker's choice there, and whether the first pass after it went to the support player.
	var ko_live := 0
	var ko_choice := {"pass": 0, "dribble": 0, "shoot": 0, "hold": 0}
	var ko_to_support := 0
	var ko_support := -1
	var ko_pending := false
	# Ticks each half ran past its whistle.
	var stoppage: Array[int] = [0, 0]
	var halftime_tick := -1
	# Substitutions, counted by the test itself per team.
	var subs: Array[int] = [0, 0]
	var sub_windows: Array[int] = [0, 0]
	var ht_subs: Array[int] = [0, 0]
	var sub_refusals: Array[int] = [0, 0]
	var window_tick: Array[int] = [-1, -1]  # tick of the team's latest in-play window
	var off_favour := 0.0
	var came_off := {}  # id -> true once substituted off
	var halftime_window := false  # from HALFTIME until the second-half kickoff goes live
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
		var was_dead := sim.dead_ball
		var hype_left: Array[int] = [sim.hype(0), sim.hype(1)]  # before the AI pays for anything this tick
		ShoutAI.act(sim, 0)
		ShoutAI.act(sim, 1)
		for t in 2:
			var refused := SubAI.act(sim, t) if _subs else 0
			sub_refusals[t] += refused
			# A refusal is only right when a cap really stands in the way.
			var full := sim.subs_made(t) + sim.queued_substitutions(t).size() >= balance.subs_per_match
			var no_window := sim.is_second_half() and not sim.in_halftime_window() \
					and sim.windows_used(t) >= balance.sub_windows
			if refused > 0 and not (full or no_window):
				_fail("seed %d tick %d: team %d's substitution refused with %d made, %d queued, %d windows" % [
					match_seed, sim.tick, t, sim.subs_made(t), sim.queued_substitutions(t).size(), sim.windows_used(t)])
		var events := sim.step()
		ticks += 1
		var halftime_now := false
		# Events up to and including a player's red may name him, though he's off the pitch once the tick ends; so may
		# the events of the tick he's substituted off in (substitutions are its last events).
		var red_now := {}
		var subbed_now := {}
		var entered := {}  # substitutes who came on this tick
		for e in events:
			if e.kind == MatchEvent.Kind.CARD and e.data["color"] == "red":
				red_now[e.player_id] = true
			elif e.kind == MatchEvent.Kind.SUBSTITUTION:
				subbed_now[e.data["out"]] = true
		# Dead-ball state through the tick, following the events in order. A dead tick may only go live: the pending
		# taker plays the restart at the start of the tick, and that's the one decision it can hold.
		var dead := was_dead
		var live_taker := -1
		var live_kind: int = MatchSim.RestartKind.NONE
		var live_pass := -1.0  # distance of the go-live pass, if he passed
		if was_dead and not sim.last_decision.is_empty():
			if sim.last_decision["holder"] != pending_taker or sim.players[pending_taker].team != pending_team:
				_fail("seed %d tick %d: player %d decided while the ball was dead (taker %d, team %d)" % [
					match_seed, sim.tick - 1, sim.last_decision["holder"], pending_taker, pending_team])
			dead = false
			live_taker = pending_taker
			live_kind = pending_kind
			halftime_window = false  # the first restart taken after HALFTIME is the second-half kickoff
			if live_kind == MatchSim.RestartKind.KICKOFF:
				ko_live += 1
				ko_choice[sim.last_decision["choice"]] += 1
				ko_pending = true
		for e in events:
			trace.append_array([e.kind, e.tick, e.player_id])
			_check_ids(sim, e, sent_off, red_now, came_off, subbed_now)
			var kind_name: String = MatchEvent.Kind.keys()[e.kind]
			if dead and e.kind in PLAY_KINDS:
				_fail("seed %d tick %d: %s while the ball was dead" % [match_seed, e.tick, kind_name])
			# Every shot ends exactly once, as its rolls said; a half never ends with one in flight (full time is
			# checked after the tick, since a save on the last tick shows only then).
			if shot_team >= 0:
				var outcome := ""
				if e.kind == MatchEvent.Kind.GOAL:
					outcome = "goal"
				elif e.kind == MatchEvent.Kind.RESTART and e.data["kind"] == MatchSim.RestartKind.GOAL_KICK:
					outcome = "wide"
				elif e.kind in PLAY_KINDS or e.kind == MatchEvent.Kind.RESTART or e.kind == MatchEvent.Kind.KICKOFF \
						or e.kind == MatchEvent.Kind.HALFTIME:
					_fail("seed %d tick %d: %s while a shot was in flight" % [match_seed, e.tick, kind_name])
				if outcome != "":
					if outcome != shot_outcome:
						_fail("seed %d tick %d: shot rolled %s but ended %s" % [match_seed, e.tick, shot_outcome, outcome])
					shot_team = -1
			elif e.kind == MatchEvent.Kind.GOAL:
				_fail("seed %d tick %d: GOAL with no shot in flight" % [match_seed, e.tick])
			match e.kind:
				MatchEvent.Kind.KICKOFF:
					kickoff = true
					restarts[MatchSim.RestartKind.KICKOFF] += 1
					dead = true
					pending_taker = e.player_id
					pending_team = sim.players[e.player_id].team
					pending_kind = MatchSim.RestartKind.KICKOFF
					ko_pending = false
					ko_support = sim.kickoff_support_id  # nothing restarts again in a tick that places the ball
				MatchEvent.Kind.HALFTIME:
					halftime_tick = e.tick
					stoppage[0] = e.tick - SimTime.TICKS_PER_HALF
					halftime_now = true
					fired_this_half.fill(false)
					halftime_window = true
				MatchEvent.Kind.SUBSTITUTION:
					var team: int = e.data["team"]
					var p_out: int = e.data["out"]
					var p_in: int = e.data["in"]
					if not dead:
						_fail("seed %d tick %d: substitution while the ball was live" % [match_seed, e.tick])
					if sent_off.has(p_out) or sent_off.has(p_in) or came_off.has(p_in):
						_fail("seed %d tick %d: substitution %d for %d involves a sent-off or substituted player" % [
							match_seed, e.tick, p_in, p_out])
					subs[team] += 1
					if halftime_window:
						ht_subs[team] += 1
					elif window_tick[team] != e.tick:
						window_tick[team] = e.tick
						sub_windows[team] += 1
					if subs[team] > balance.subs_per_match or sub_windows[team] > balance.sub_windows:
						_fail("seed %d tick %d: team %d at %d substitutions in %d windows" % [
							match_seed, e.tick, team, subs[team], sub_windows[team]])
					came_off[p_out] = true
					entered[p_in] = true
					if pending_taker == p_out:
						pending_taker = p_in  # the substitute takes the restart where he stood
					if ko_support == p_out:
						ko_support = p_in
					off_favour += sim.players[p_out].favour  # frozen once he's off
					bench.erase(p_in)
					bench[p_out] = sim.players[p_out].position  # from now on he must stay put
				MatchEvent.Kind.SHOUT_FIRED:
					var team: int = e.data["team"]
					var id: String = e.data["shout"]
					var s := manager.shouts[slot_of[id]]
					var i: int = team * MatchSim.SHOUT_SLOTS + slot_of[id]
					fired[id] = fired.get(id, 0) + 1
					hype_spent[team] += s.hype_cost
					if s.hype_cost > hype_left[team]:
						_fail("seed %d tick %d: team %d fired %s for %d with %d hype" % [
							match_seed, e.tick, team, id, s.hype_cost, hype_left[team]])
					hype_left[team] -= s.hype_cost
					if last_fired[i] >= 0 and e.tick < last_fired[i] + SimTime.seconds_to_ticks(s.cooldown_seconds):
						_fail("seed %d tick %d: team %d fired %s on cooldown (last %d)" % [
							match_seed, e.tick, team, id, last_fired[i]])
					if s.once_per_half and fired_this_half[i]:
						_fail("seed %d tick %d: team %d fired %s twice in a half" % [match_seed, e.tick, team, id])
					last_fired[i] = e.tick
					fired_this_half[i] = true
					var key := "%d:%s" % [team, id]
					if not shout_ends.has(key):
						shout_ends[key] = []
					shout_ends[key].append(e.tick + SimTime.seconds_to_ticks(s.duration_seconds))
				MatchEvent.Kind.SHOUT_ENDED:
					var key := "%d:%s" % [e.data["team"], e.data["shout"]]
					var due: Array = shout_ends.get(key, [])
					if due.is_empty() or due[0] != e.tick:
						_fail("seed %d tick %d: %s ended, expected %s" % [match_seed, e.tick, key, due])
					else:
						due.pop_front()
				MatchEvent.Kind.FULL_TIME:
					stoppage[1] = e.tick + 1 - (halftime_tick + SimTime.TICKS_PER_HALF)
				MatchEvent.Kind.RESTART:
					restarts[e.data["kind"]] += 1
					dead = true
					ko_pending = false
					pending_taker = e.player_id
					pending_team = e.data["team"]
					pending_kind = e.data["kind"]
					if sim.players[e.player_id].team != pending_team:
						_fail("seed %d tick %d: %s taker %d isn't on team %d" % [
							match_seed, e.tick, MatchSim.RestartKind.keys()[pending_kind], e.player_id, pending_team])
				MatchEvent.Kind.INTERCEPT:
					release_intercepts += int(passed)  # one contest per tick, so this is this tick's pass
				MatchEvent.Kind.SHOT:
					shots += 1
					on_target += int(e.data["on_target"])
					shot_dist += e.data["distance"]
					shot_team = sim.players[e.player_id].team
					shot_outcome = "goal" if e.data["goal"] else ("saved" if e.data["on_target"] else "wide")
				MatchEvent.Kind.PASS:
					passes += 1
					passed = true
					if e.player_id == live_taker:
						live_pass = e.data["distance"]
					if ko_pending:
						ko_to_support += int(e.data["to"] == ko_support)
						ko_pending = false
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
					dead = true
					# Grace only changes at a retarget, a Wretch or a red, so the split after the step is the goal's.
					var team := sim.players[e.player_id].team
					pupil_goals += int(sim.pupils_on(team) > sim.pupils_on(1 - team))
					even_goals += int(sim.pupils_on(team) == sim.pupils_on(1 - team))
		if dead != sim.dead_ball:
			_fail("seed %d tick %d: events say dead %s but dead_ball is %s" % [match_seed, sim.tick - 1, dead, sim.dead_ball])
		dead_ticks += int(sim.dead_ball)
		if sim.dead_ball and sim.ball.holder_id >= 0:
			_fail("seed %d tick %d: ball held by %d while dead" % [match_seed, sim.tick, sim.ball.holder_id])
		var bp := sim.ball.position
		if not sim.dead_ball and (bp.x < 0.0 or bp.x > MatchSim.PITCH_SIZE.x or bp.y < 0.0 or bp.y > MatchSim.PITCH_SIZE.y):
			_fail("seed %d tick %d: ball at %s is off the pitch while live" % [match_seed, sim.tick, bp])
		# Saved: the defending side has the ball (its keeper, or the sim's stand-in for a sent-off keeper).
		if shot_team >= 0 and sim.ball.holder_id >= 0:
			if sim.players[sim.ball.holder_id].team == shot_team or shot_outcome != "saved":
				_fail("seed %d tick %d: shot rolled %s but player %d has the ball" % [
					match_seed, sim.tick - 1, shot_outcome, sim.ball.holder_id])
			shot_team = -1
		if shot_team >= 0 and sim.is_finished():
			_fail("seed %d tick %d: full time while a shot was in flight" % [match_seed, sim.tick - 1])
		# A throw-in, corner or kickoff is passed (a throw-in within throw_range), or held only when nothing is in range.
		if live_kind in [MatchSim.RestartKind.THROW_IN, MatchSim.RestartKind.CORNER, MatchSim.RestartKind.KICKOFF]:
			var d := sim.last_decision
			if d["choice"] == "hold" and (d["pass_targets"] as Dictionary).is_empty():
				set_piece_holds += 1
			elif d["choice"] != "pass" or live_pass < 0.0 \
					or (live_kind == MatchSim.RestartKind.THROW_IN and live_pass > balance.throw_range):
				_fail("seed %d tick %d: %s taken as %s (pass %.1f m)" % [
					match_seed, sim.tick - 1, MatchSim.RestartKind.keys()[live_kind], d["choice"], live_pass])
		for id: int in red_now:
			bench[id] = sim.players[id].position  # from now on he must stay put, like the bench
		for id: int in entered:
			if sim.players[id].favour != balance.sub_entry_favour:
				_fail("seed %d tick %d: substitute %d came on at favour %.2f" % [match_seed, sim.tick - 1, id, sim.players[id].favour])
		var on_pitch: Array[int] = [0, 0]
		var red_off: Array[int] = [0, 0]
		for p in sim.players:
			on_pitch[p.team] += int(p.on_pitch)
			red_off[p.team] += int(sent_off.has(p.id))
			if p.on_pitch and came_off.has(p.id):
				_fail("seed %d tick %d: player %d is back on after being substituted" % [match_seed, sim.tick, p.id])
		for t in 2:
			if on_pitch[t] != MatchSim.STARTERS - red_off[t]:
				_fail("seed %d tick %d: team %d has %d on the pitch with %d sent off" % [
					match_seed, sim.tick, t, on_pitch[t], red_off[t]])
		longest_chain = maxi(longest_chain, maxi(sim.pass_chain(0), sim.pass_chain(1)))
		if controlling >= 0:
			if not sim.last_decision.is_empty() and sim.last_decision["holder"] == controlling:
				_fail("seed %d tick %d: player %d decided during his first touch" % [match_seed, sim.tick - 1, controlling])
			# A kickoff places everyone, and a stoppage's substitution takes a player off to the bench.
			if not kickoff and not subbed_now.has(controlling) and sim.players[controlling].position != held_at:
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
		for t in 2:
			if sim.hype(t) < 0 or sim.hype(t) > balance.hype_max:
				_fail("seed %d tick %d: team %d hype %d outside 0-%d" % [match_seed, sim.tick, t, sim.hype(t), balance.hype_max])
			if halftime_now and sim.hype(t) != 0:
				_fail("seed %d tick %d: team %d hype %d after the halftime kickoff" % [match_seed, sim.tick, t, sim.hype(t)])
		shout_ticks += int(not sim.active_shouts.is_empty())
		# Shouts on one attribute don't stack: nobody is above base + Grace + the largest active delta on it.
		var largest := {}  # id * attribute count + attribute -> largest active delta
		for a in sim.active_shouts:
			for id: int in a.targets:
				for attr: int in a.shout.attr_deltas:
					var k := id * PlayerState.Attr.size() + attr
					largest[k] = maxi(largest.get(k, -1000), a.shout.attr_deltas[attr])
		for p in sim.players:
			if not p.on_pitch:
				continue
			for attr in PlayerState.Attr.size():
				var grace := balance.grace_bonus if p.is_graced and attr == p.best_base_attr() else 0
				var bound := clampi(p.base_attrs[attr] + grace + largest.get(p.id * PlayerState.Attr.size() + attr, 0), 1, 100)
				if p.attr(attr) > bound:
					_fail("seed %d tick %d: player %d %s %d above %d" % [
						match_seed, sim.tick, p.id, PlayerState.Attr.keys()[attr], p.attr(attr), bound])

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
		moved -= (balance.sub_entry_favour - PlayerState.FAVOUR_NEUTRAL) * subs[t]  # set on entry, not tallied
		if absf(tally - moved) > TALLY_EPSILON:
			_fail("seed %d team %d: favour tally %.3f doesn't match favour change %.3f" % [match_seed, t, tally, moved])
		if subs[t] != sim.subs_made(t) or sub_windows[t] != sim.windows_used(t):
			_fail("seed %d team %d: counted %d substitutions in %d windows, sim says %d in %d" % [
				match_seed, t, subs[t], sub_windows[t], sim.subs_made(t), sim.windows_used(t)])
	for p in sim.players:
		trace.append(p.position)
		trace.append(p.favour)
	trace.append(sim.tilt)
	trace.append_array([sim.hype(0), sim.hype(1)])
	return {
		"subs": subs,
		"sub_windows": sub_windows,
		"ht_subs": ht_subs,
		"sub_refusals": sub_refusals,
		"off_favour": off_favour,
		"fired": fired,
		"hype_spent": hype_spent,
		"hype_earned": sim.hype_earned,
		"shout_ticks": shout_ticks,
		"ko_live": ko_live,
		"ko_choice": ko_choice,
		"ko_to_support": ko_to_support,
		"stoppage": stoppage,
		"restarts": restarts,
		"dead_ticks": dead_ticks,
		"set_piece_holds": set_piece_holds,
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


## Every player an event names must be on the pitch, except a player sent off or substituted off this tick (up to his
## red or substitution), and nothing may name a player after he left.
func _check_ids(sim: MatchSim, e: MatchEvent, sent_off: Dictionary, red_now: Dictionary, came_off: Dictionary,
		subbed_now: Dictionary) -> void:
	var ids: Array = [e.player_id]
	for key in ID_KEYS:
		if e.data.has(key):
			ids.append(e.data[key])
	for id: int in ids:
		if id < 0:
			continue
		if sent_off.has(id) or came_off.has(id):
			_fail("tick %d: event %s names player %d after he left" % [e.tick, MatchEvent.Kind.keys()[e.kind], id])
		elif not sim.players[id].on_pitch and not red_now.has(id) and not subbed_now.has(id):
			_fail("tick %d: event %s names off-pitch player %d" % [e.tick, MatchEvent.Kind.keys()[e.kind], id])


func _fail(message: String) -> void:
	if not _failed:
		printerr("FAIL: " + message)
	_failed = true
