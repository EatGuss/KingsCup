class_name MatchSim
extends RefCounted
## Deterministic match simulation with no scene tree. Call step() once per tick until is_finished().
## Same seed + same BalanceData = same match.

const PITCH_SIZE: Vector2 = Vector2(105.0, 68.0)
const CENTRE: Vector2 = Vector2(52.5, 34.0)
const SQUAD_SIZE: int = 18
const STARTERS: int = 11
# shortcut: hardcoded 4-4-2 in the attack frame (own goal at x = 0); load from data/formations/ once formations exist.
const FORMATION_442: Array[Vector2] = [
	Vector2(4, 34),
	Vector2(18, 10), Vector2(18, 26), Vector2(18, 42), Vector2(18, 58),
	Vector2(35, 10), Vector2(35, 26), Vector2(35, 42), Vector2(35, 58),
	Vector2(50, 28), Vector2(50, 40),
]
# shortcut: the two FWD slots are the runners; formation data will mark runners per slot.
const FORWARD_SLOTS: Array[int] = [9, 10]
# shortcut: the four DEF slots are the back line; formation data will mark back-line slots.
const BACK_LINE_SLOTS: Array[int] = [1, 2, 3, 4]
## Unit offsets (attack frame) checked around a spot when looking for space; scaled by space_probe.
const SPACE_PROBES: Array[Vector2] = [
	Vector2(0, 0), Vector2(0, 1), Vector2(0, -1), Vector2(1, 0), Vector2(1, 1), Vector2(1, -1),
]
# shortcut: bench parked in fixed spots just off the touchline; the view will own dugout placement.
const BENCH_Y: float = -5.0
const BENCH_X_START: float = 30.0
const BENCH_X_STEP: float = 3.0
## Attack-frame x where the final third starts.
const FINAL_THIRD_X: float = 70.0

## What changed a player's favour. Indexes favour_gained and favour_lost.
enum FavourSource {
	SHORT_PASS, QUICK_PASS, FINAL_THIRD, ASSIST, GOAL, GOAL_MOVE, LONG_BALL, LOST_BALL, FOUL, YELLOW, CLEAN_TACKLE,
	INTERCEPTION, DRIFT,
}

var tick: int = 0
var score: Array[int] = [0, 0]
## Every player in the match, starters and bench. Index == id; built once and never reordered.
var players: Array[PlayerState] = []
var ball: BallState = BallState.new()
## The holder's options this tick, for the debug overlay. Read-only; {} when nobody holds the ball.
## Keys: holder, choice, pass_targets {id: score}, pass_aims {id: Vector2 aim, through-ball lead included},
## pass_to (the chosen pass's receiver, -1 unless choice is "pass"), plus shoot and dribble when they were options.
var last_decision: Dictionary = {}
## Favour actually applied this match (after clamping), indexed [team][FavourSource]: gains (positive) and losses
## (negative). Read-only.
var favour_gained: Array[PackedFloat64Array] = []
var favour_lost: Array[PackedFloat64Array] = []
## Favour that would have applied but didn't (lost ball while a Wretch), indexed like favour_lost. Read-only.
var favour_skipped: Array[PackedFloat64Array] = []
## The pitch's slope, from -pupil_count to +pupil_count; follows pupils on home - pupils on away with a lag of
## tilt_lag_seconds. Read-only; downhill_x() turns it into a direction.
var tilt: float = 0.0

var _balance: BalanceData
var _tackle_cooldown_ticks: int
var _quick_pass_ticks: int
var _favour_drift_ticks: int
var _wretch_drift_ticks: int
var _retarget_ticks: int
var _tilt_lag_ticks: int
## Pupils locked on each team; the rest are wandering.
var _pupils: Array[int] = [0, 0]
var _tilt_target: int = 0
## Tilt change per tick, set so the gap to a new target closes in tilt_lag_seconds.
var _tilt_rate: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _events: Array[MatchEvent] = []
var _on_pitch_ids: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array()]
var _first_kickoff_team: int = 0
var _restart_tick: int = -1
var _possession_team: int = -1
## Runners of the possession team are running; set at run_trigger_x, cleared on loss of possession.
var _runs_on: bool = false
## Where the ball was last held; runs are measured from here so they don't chase a pass in flight.
var _run_anchor: Vector2 = CENTRE
var _held_since_tick: int = 0
var _dribbler_id: int = -1
var _chain: Array[int] = [0, 0]
var _last_complete_passer: int = -1
var _last_complete_receiver: int = -1
# The pass currently in flight, if any.
var _passer_id: int = -1
var _pass_receiver_id: int = -1
var _pass_origin: Vector2 = Vector2.ZERO
var _pass_ticks_held: int = 0
var _release_tick: int = -1


## Builds both 18-player squads (11 starters in a 4-4-2, 7 on the bench) and lines up the opening kickoff.
## The KICKOFF event comes back from the first step().
func _init(match_seed: int, balance: BalanceData) -> void:
	_balance = balance
	_tackle_cooldown_ticks = SimTime.seconds_to_ticks(balance.tackle_cooldown_seconds)
	_quick_pass_ticks = SimTime.seconds_to_ticks(balance.quick_pass_seconds)
	_favour_drift_ticks = SimTime.seconds_to_ticks(balance.favour_drift_seconds)
	_wretch_drift_ticks = SimTime.seconds_to_ticks(balance.wretch_drift_seconds)
	_retarget_ticks = maxi(1, SimTime.seconds_to_ticks(balance.pupil_retarget_seconds))
	_tilt_lag_ticks = maxi(1, SimTime.seconds_to_ticks(balance.tilt_lag_seconds))
	var zeros := PackedFloat64Array()
	zeros.resize(FavourSource.size())
	favour_gained = [zeros.duplicate(), zeros.duplicate()]
	favour_lost = [zeros.duplicate(), zeros.duplicate()]
	favour_skipped = [zeros.duplicate(), zeros.duplicate()]
	_rng.seed = match_seed
	for team in 2:
		for i in SQUAD_SIZE:
			var p := PlayerState.new(players.size(), team, balance)
			if i < STARTERS:
				p.on_pitch = true
				p.is_keeper = i == 0
				p.is_runner = i in FORWARD_SLOTS
				p.is_back_line = i in BACK_LINE_SLOTS
				p.home_position = FORMATION_442[i]
			else:
				p.position = _bench_spot(team, i - STARTERS)
				p.target = p.position
			players.append(p)
	_rebuild_on_pitch()
	_kickoff(_first_kickoff_team)


## Advances exactly one tick and returns the events from it.
## Kickoff ticks are frozen: players are placed and nobody acts until the next tick.
func step() -> Array[MatchEvent]:
	assert(not is_finished(), "step() called after full time")
	last_decision = {}
	if tick == SimTime.HALFTIME_TICK:
		_emit(MatchEvent.Kind.HALFTIME)
		_kickoff(1 - _first_kickoff_team)
	if tick > 0:
		_drift_favour()
	if tick % SimTime.HALFTIME_TICK % _retarget_ticks == 0:  # each half's kickoff, then every retarget interval
		_retarget_pupils()
	tilt = move_toward(tilt, _tilt_target, _tilt_rate)
	if tick != _restart_tick:
		_decide()
	if tick != _restart_tick:  # a goal inside _decide() restarts play mid-tick
		_move_players()
		_resolve_tackle()
		_update_ball()
	if tick == SimTime.TICKS_PER_MATCH - 1:
		_emit(MatchEvent.Kind.FULL_TIME)
	tick += 1
	var out := _events
	_events = []
	return out


## True once all ticks have been played.
func is_finished() -> bool:
	return tick >= SimTime.TICKS_PER_MATCH


## The team in possession: whoever last gained the ball, kept while it's loose (a pass in flight, a rebound). Read-only.
func possession_team() -> int:
	return _possession_team


## Completed passes in a row by `team` in its current possession; reset when the other team gains the ball and at
## kickoffs. Read-only.
func pass_chain(team: int) -> int:
	return _chain[team]


## Pupils locked on `team` right now. Read-only.
func pupils_on(team: int) -> int:
	return _pupils[team]


## The slope along world x, -1..1: positive runs downhill toward x = 105, and 1 is full tilt. The pitch slopes down
## toward the goal of the team with fewer pupils. Read-only.
func downhill_x() -> float:
	# tilt > 0: home has more pupils, so it runs down to the goal away defends, which is the one home attacks.
	return attack_dir(0) * tilt / maxi(1, _balance.pupil_count)


## +1 if `team` attacks towards x = 105 this half, -1 if towards x = 0.
func attack_dir(team: int) -> float:
	var first_half := 1.0 if team == 0 else -1.0
	return first_half if tick < SimTime.HALFTIME_TICK else -first_half


func _decide() -> void:
	_dribbler_id = -1
	if ball.holder_id < 0 or tick < players[ball.holder_id].controlling_until_tick:
		return  # nobody on the ball, or the holder is still taking his first touch
	var b := _balance
	var h := players[ball.holder_id]
	var goal_dist := h.position.distance_to(_goal_for(h.team))

	var shoot := -INF
	var quality := (1.0 - goal_dist / b.shoot_range) * _attr_ratio(h, PlayerState.Attr.FINISHING)
	if quality >= b.shot_min_quality:
		shoot = b.w_shoot * quality + _noise()
	var dribble := -INF
	if not h.is_keeper:
		var space := _nearest_opponent_dist(h.team, h.position)
		dribble = b.w_dribble_space * clampf(space / b.dribble_space_norm, 0.0, 1.0) + _noise()

	var pass_targets := {}
	var pass_aims := {}
	var best_pass := -INF
	var pass_to := -1
	var pass_aim := Vector2.ZERO
	var pass_through := false
	var pass_range := b.pass_max_range * _attr_ratio(h, PlayerState.Attr.VISION)
	var h_x := _to_frame(h.team, h.position).x
	# Keeping the ball is only worth something when an opponent is close.
	var pressure := clampf(1.0 - _nearest_opponent_dist(h.team, h.position) / b.pressure_radius, 0.0, 1.0)
	for id: int in _on_pitch_ids[h.team]:
		var t := players[id]
		if id == h.id:
			continue
		# Runners get a through ball: aimed ahead of them, along their run.
		var lead := 0.0
		if t.role == PlayerState.Role.MAKING_RUN:
			lead = minf(b.through_ball_lead, t.position.distance_to(t.target))
		var aim := t.position + t.position.direction_to(t.target) * lead
		if h.position.distance_to(aim) > pass_range:
			continue
		var fwd := _to_frame(t.team, aim).x - h_x
		var progress := fwd / b.pass_max_range if fwd >= b.pass_min_progress else 0.0
		var open_receiver := clampf(_nearest_opponent_dist(h.team, aim) / b.openness_norm, 0.0, 1.0)
		var open_lane := clampf(_lane_clearance(h.team, _release_point(h, aim), aim) / b.lane_norm, 0.0, 1.0)
		var open := open_receiver * open_lane * _attr_ratio(h, PlayerState.Attr.PASSING)
		# Roughly P(complete) * (value of keeping the ball under pressure + ground gained).
		var s := open * (b.w_pass_retain * pressure + b.w_pass_progress * progress) + _noise()
		pass_targets[id] = s
		pass_aims[id] = aim
		if s > best_pass:
			best_pass = s
			pass_to = id
			pass_aim = aim
			pass_through = lead > 0.0

	var choice := "hold"
	var best := -INF
	if pass_to >= 0:
		choice = "pass"
		best = best_pass
	if shoot > best:
		choice = "shoot"
		best = shoot
	if dribble > best:
		choice = "dribble"
	last_decision = {
		"holder": h.id,
		"choice": choice,
		"pass_targets": pass_targets,
		"pass_aims": pass_aims,
		"pass_to": pass_to if choice == "pass" else -1,
	}
	if shoot > -INF:
		last_decision["shoot"] = shoot
	if dribble > -INF:
		last_decision["dribble"] = dribble

	match choice:
		"pass":
			_pass(h, players[pass_to], pass_aim, pass_through)
		"shoot":
			_shoot(h, goal_dist)
		"dribble":
			_dribbler_id = h.id


## Releases the ball from `h` toward `aim` (the receiver's feet, or ahead of a runner for a through ball), rotated
## about the passer by a pass error that grows with distance and pressure and shrinks with passing.
## Offside is judged here at release, so `aim` may lie beyond the line.
func _pass(h: PlayerState, t: PlayerState, aim: Vector2, through: bool) -> void:
	var b := _balance
	var dist := h.position.distance_to(aim)
	var err := _rng.randf_range(-1.0, 1.0) * b.pass_error_max \
			* (1.0 - h.attr(PlayerState.Attr.PASSING) / 100.0) \
			* clampf(dist / b.pass_max_range, b.pass_error_min_factor, 1.0)
	if _nearest_opponent_dist(h.team, h.position) <= b.tackle_range:
		err *= b.pressure_error_mult
	var actual := h.position + (aim - h.position).rotated(err)
	_emit(MatchEvent.Kind.PASS, h.id, {"to": t.id, "distance": dist, "through": through, "error": err})
	if dist >= b.long_ball_min:
		_add_favour(h, b.favour_long_ball, FavourSource.LONG_BALL)
	_passer_id = h.id
	_pass_receiver_id = t.id
	_pass_origin = h.position
	_pass_ticks_held = tick - _held_since_tick
	_release_tick = tick
	ball.holder_id = -1
	ball.last_touch_team = h.team
	ball.position = _release_point(h, actual)
	ball.velocity = h.position.direction_to(actual) * b.pass_speed
	ball.aim = actual
	ball.intended_aim = aim
	ball.in_flight = true


## Where a pass from `h` toward `aim` leaves the passer's control. Lanes and first-tick contests start here, so a
## presser beside or behind the passer doesn't block every pass.
func _release_point(h: PlayerState, aim: Vector2) -> Vector2:
	return h.position + h.position.direction_to(aim) * _balance.control_radius


func _shoot(h: PlayerState, dist: float) -> void:
	var b := _balance
	var on_target := _rng.randf() < b.shot_on_target_base * _attr_ratio(h, PlayerState.Attr.FINISHING)
	var goal := on_target and _rng.randf() < b.shot_beat_keeper_base * (1.0 - dist / b.shoot_range)
	_emit(MatchEvent.Kind.SHOT, h.id, {"goal": goal, "on_target": on_target, "distance": dist})
	if goal:
		var assist := _last_complete_passer if _last_complete_receiver == h.id else -1
		var chain := _chain[h.team]
		_emit(MatchEvent.Kind.GOAL, h.id, {"chain": chain, "assist_id": assist})
		score[h.team] += 1
		_add_favour(h, b.favour_goal, FavourSource.GOAL)
		if chain >= b.goal_move_passes:
			_add_favour(h, b.favour_goal_move, FavourSource.GOAL_MOVE)
		if assist >= 0:
			_add_favour(players[assist], b.favour_assist, FavourSource.ASSIST)
		_kickoff(1 - h.team)
	else:
		_give_ball(_keeper_of(1 - h.team))


func _move_players() -> void:
	var holder: PlayerState = players[ball.holder_id] if ball.holder_id >= 0 else null
	var press_id := -1
	var chase_ids: Array[int] = [-1, -1]
	if holder:
		press_id = _nearest(1 - holder.team, holder.position, false)
	else:
		for t in 2:
			var receiver_chases := t == ball.last_touch_team and _pass_receiver_id >= 0
			chase_ids[t] = _pass_receiver_id if receiver_chases else _nearest(t, ball.position, false)
	if _possession_team >= 0 and _to_frame(_possession_team, ball.position).x >= _balance.run_trigger_x:
		_runs_on = true
	if ball.holder_id >= 0:
		_run_anchor = ball.position  # frozen while a pass is in flight
	for t in 2:
		for id: int in _on_pitch_ids[t]:
			var p := players[id]
			p.role = PlayerState.Role.SUPPORT
			if id == _dribbler_id:
				p.target = _goal_for(t)
			elif id == press_id:
				p.target = holder.position
				p.role = PlayerState.Role.PRESS
			elif id == ball.holder_id and tick < p.controlling_until_tick:
				p.target = p.position  # first touch: holds the ball in place
			elif id == chase_ids[t]:
				# The intended receiver runs to where he expects the pass (its intended aim), so a misplaced pass
				# becomes a contest; once it has arrived or is loose, everyone goes for the ball. Clamped because a
				# misplaced pass near a touchline can be released just outside the pitch.
				var chase := ball.intended_aim if ball.in_flight and id == _pass_receiver_id else ball.position
				p.target = chase.clamp(Vector2.ZERO, PITCH_SIZE)
				if t != ball.last_touch_team:
					p.role = PlayerState.Role.PRESS
			else:
				var spot := _shape_spot(p)
				var max_x := PITCH_SIZE.x
				# The back line holds its height while the ball is further out. Once the ball reaches the line,
				# the plain shape spot takes over, and that is always goal-side of the ball.
				if p.is_back_line and t != _possession_team:
					var line := _balance.defensive_line_min
					if _to_frame(t, ball.position).x > line:
						spot.x = maxf(spot.x, line)
				if _runs_on and p.is_runner and t == _possession_team:
					# Run ahead of where the ball was last held, in its own lane, held at the offside line (or that
					# point, if it's already past the line).
					p.role = PlayerState.Role.MAKING_RUN
					var anchor_x := _to_frame(t, _run_anchor).x
					max_x = maxf(offside_x(t), anchor_x)
					spot.x = minf(anchor_x + _balance.run_depth, max_x)
				if t == _possession_team and not p.is_keeper and id != ball.holder_id:
					spot = _find_space(t, spot, max_x)
				p.target = _to_frame(t, spot)
			var before := p.position
			p.position = p.position.move_toward(p.target, _move_speed(p))
			p.velocity = p.position - before


## Formation slot shifted towards the ball, pushed up when the team has possession, in p's attack frame.
func _shape_spot(p: PlayerState) -> Vector2:
	var b := _balance
	var k := b.keeper_shift_factor if p.is_keeper else 1.0
	var ball_frame := _to_frame(p.team, ball.position)
	var slot := p.home_position
	slot.x += (ball_frame.x - CENTRE.x) * b.shift_x * k
	slot.y += (ball_frame.y - CENTRE.y) * b.shift_y * k
	if p.team == _possession_team and not p.is_keeper:
		slot.x += b.possession_push
	return slot.clamp(Vector2.ZERO, PITCH_SIZE)


## The probe point around `spot` (attack frame) farthest from any opponent, x capped at `max_x` and clamped to
## the pitch. Ties keep the earlier probe, so the spot itself wins ties.
func _find_space(team: int, spot: Vector2, max_x: float) -> Vector2:
	var best := spot
	var best_d := -1.0
	for offset: Vector2 in SPACE_PROBES:
		var c := spot + offset * _balance.space_probe
		c.x = minf(c.x, max_x)
		c = c.clamp(Vector2.ZERO, PITCH_SIZE)
		var d := _nearest_opponent_dist(team, _to_frame(team, c))
		if d > best_d:
			best_d = d
			best = c
	return best


## Attack-frame x (own goal at x = 0) of the offside line `team` attacks against: the opponents' second-last
## on-pitch player, keeper included. Read-only; uses current positions.
func offside_x(team: int) -> float:
	var last := -INF
	var second := -INF
	for id: int in _on_pitch_ids[1 - team]:
		var x := _to_frame(team, players[id].position).x
		if x > last:
			second = last
			last = x
		elif x > second:
			second = x
	return second


## Metres per tick for `p` this tick. The single place tilt will act on players.
func _move_speed(p: PlayerState) -> float:
	var b := _balance
	var speed := lerpf(b.player_speed_min, b.player_speed_max, p.attr(PlayerState.Attr.PACE) / 100.0)
	if p.id == ball.holder_id:
		speed *= b.dribble_speed_factor
	# Faster running downhill, slower uphill: the share of his movement along the slope, times its steepness.
	speed *= 1.0 + b.tilt_speed_mult * p.position.direction_to(p.target).x * downhill_x()
	return speed


func _resolve_tackle() -> void:
	# Runs after _decide(), so a holder who released the ball this tick is already gone. Keepers have it in hands.
	if ball.holder_id < 0 or players[ball.holder_id].is_keeper:
		return
	var h := players[ball.holder_id]
	# Nearest opponent in range who isn't still beaten. One holder, so at most one tackle per tick.
	var tk: PlayerState = null
	var best_d := _balance.tackle_range
	for id: int in _on_pitch_ids[1 - h.team]:
		var p := players[id]
		var d := p.position.distance_to(h.position)
		if tick >= p.tackle_ready_tick and d <= best_d:
			best_d = d
			tk = p
	if tk == null:
		return
	var resist := (h.attr(PlayerState.Attr.STRENGTH) + h.attr(PlayerState.Attr.PACE)) / 2.0
	var won := _rng.randf() < _balance.tackle_base_chance * tk.attr(PlayerState.Attr.TACKLING) / resist
	_emit(MatchEvent.Kind.TACKLE, tk.id, {"won": won})
	if won:
		_add_favour(h, _balance.favour_lost_ball, FavourSource.LOST_BALL)
		_add_favour(tk, _balance.favour_clean_tackle, FavourSource.CLEAN_TACKLE)
		_give_ball(tk)
	else:
		tk.tackle_ready_tick = tick + _tackle_cooldown_ticks + 1
		if _rng.randf() < _balance.foul_chance:
			_foul(tk, h)


## `tk` fouled `h` with a failed tackle: a favour penalty, maybe a yellow, and a second yellow sends him off.
func _foul(tk: PlayerState, h: PlayerState) -> void:
	var b := _balance
	# shortcut: no free kicks; the fouled holder plays on. Add free kicks with set pieces.
	_emit(MatchEvent.Kind.FOUL, tk.id, {"victim": h.id})
	_add_favour(tk, b.favour_foul, FavourSource.FOUL)
	if _rng.randf() >= b.yellow_chance:
		return
	tk.yellow_cards += 1
	_emit(MatchEvent.Kind.CARD, tk.id, {"color": "yellow"})
	_add_favour(tk, b.favour_yellow, FavourSource.YELLOW)
	if tk.yellow_cards >= 2:
		_send_off(tk)


## Red card: `p` leaves the pitch for the rest of the match, parked by his bench, and his team plays on a player
## short. He fouled, so his team isn't in possession and he's not the holder, passer or receiver.
func _send_off(p: PlayerState) -> void:
	_lose_grace(p)  # before the red, so no event names him after it
	_emit(MatchEvent.Kind.CARD, p.id, {"color": "red"})
	p.on_pitch = false
	p.role = PlayerState.Role.SUPPORT
	# shortcut: a sent-off keeper isn't replaced, and _keeper_of() falls back to the first on-pitch player; put an
	# outfield player in goal once substitutions exist.
	p.position = _bench_spot(p.team, SQUAD_SIZE - STARTERS)  # just past the last bench player
	p.velocity = Vector2.ZERO
	p.target = p.position
	_rebuild_on_pitch()


## Moves the ball one tick: glued to the holder, or rolling loose and contested.
## The single place tilt will act on the ball.
func _update_ball() -> void:
	if ball.holder_id >= 0:
		var h := players[ball.holder_id]
		ball.position = h.position
		ball.velocity = h.velocity
		return
	var from := ball.position
	if ball.in_flight:
		# A pass flies straight at pass_speed, then dies at its aim and rolls on as a loose ball.
		if from.distance_to(ball.aim) <= _balance.pass_speed:
			ball.position = ball.aim
			ball.velocity *= _balance.pass_arrive_factor
			ball.in_flight = false
		else:
			ball.position += ball.velocity
	else:
		ball.velocity.x += _balance.tilt_ball_accel * downhill_x()  # a loose ball rolls downhill
		ball.position += ball.velocity
		ball.velocity *= _balance.ball_friction

	var winner: PlayerState = null
	var best := -INF
	var release := tick == _release_tick
	for t in 2:
		for id: int in _on_pitch_ids[t]:
			if id == _passer_id and release:
				continue
			var p := players[id]
			# On the release tick, an opponent beside or behind the release point can't reach the ball (1b rule).
			if release and t != ball.last_touch_team and not _ahead_of_release(p.position, from, ball.position):
				continue
			var closest := Geometry2D.get_closest_point_to_segment(p.position, from, ball.position)
			if p.position.distance_to(closest) > _balance.control_radius:
				continue
			var roll := (p.attr(PlayerState.Attr.PACE) + p.attr(PlayerState.Attr.STRENGTH)) / 200.0 \
					* _rng.randf_range(_balance.contest_roll_min, _balance.contest_roll_max)
			if id == _pass_receiver_id:
				roll += _balance.receiver_bonus
			if roll > best:
				best = roll
				winner = p
	if winner:
		_win_loose_ball(winner)
	elif not Rect2(Vector2.ZERO, PITCH_SIZE).has_point(ball.position):
		# shortcut: no set pieces; the nearest opponent just gets the ball. Add throw-ins/corners with set pieces.
		var team := 1 - ball.last_touch_team
		var p := players[_nearest(team, ball.position, true)]
		_emit(MatchEvent.Kind.OUT, -1, {"to": p.id})
		_give_ball(p)


func _win_loose_ball(p: PlayerState) -> void:
	var kind := MatchEvent.Kind.LOOSE_BALL_WON
	var data := {}
	var passer := _passer_id
	if p.team != ball.last_touch_team:
		kind = MatchEvent.Kind.INTERCEPT
	elif passer >= 0 and p.id != passer:
		kind = MatchEvent.Kind.PASS_COMPLETE
		data = {
			"passer": passer,
			"receiver": p.id,
			"distance": _pass_origin.distance_to(p.position),
			"ticks_held": _pass_ticks_held,
		}
	_give_ball(p)
	p.controlling_until_tick += _balance.first_touch_ticks
	if kind == MatchEvent.Kind.PASS_COMPLETE:
		_chain[p.team] += 1
		_last_complete_passer = passer
		_last_complete_receiver = p.id
	_emit(kind, p.id, data)
	var b := _balance
	if kind == MatchEvent.Kind.INTERCEPT:
		if passer >= 0:
			_add_favour(players[passer], b.favour_lost_ball, FavourSource.LOST_BALL)
		_add_favour(p, b.favour_interception, FavourSource.INTERCEPTION)
	elif kind == MatchEvent.Kind.PASS_COMPLETE:
		var pp := players[passer]
		if data["distance"] <= b.short_pass_max:
			_add_favour(pp, b.favour_short_pass, FavourSource.SHORT_PASS)
		if data["ticks_held"] <= _quick_pass_ticks:
			_add_favour(pp, b.favour_quick_pass, FavourSource.QUICK_PASS)
		if _to_frame(p.team, p.position).x >= FINAL_THIRD_X:
			_add_favour(pp, b.favour_final_third, FavourSource.FINAL_THIRD)


## Puts the ball at `p`'s feet. A change of team resets the losing side's pass chain and the assist record.
func _give_ball(p: PlayerState) -> void:
	if p.team != _possession_team:
		if _possession_team >= 0:
			_chain[_possession_team] = 0
		_last_complete_passer = -1
		_last_complete_receiver = -1
		_possession_team = p.team
		_runs_on = false
	ball.holder_id = p.id
	ball.last_touch_team = p.team
	ball.position = p.position
	ball.velocity = p.velocity
	ball.in_flight = false
	_held_since_tick = tick
	p.controlling_until_tick = tick + 1  # no first touch: decides next tick (_win_loose_ball adds one)
	_passer_id = -1
	_pass_receiver_id = -1


func _kickoff(team: int) -> void:
	for t in 2:
		for id: int in _on_pitch_ids[t]:
			var p := players[id]
			var slot := p.home_position
			slot.x = minf(slot.x, CENTRE.x)
			p.position = _to_frame(t, slot)
			p.velocity = Vector2.ZERO
			p.target = p.position
	var kicker := players[_most_advanced(team)]
	kicker.position = CENTRE
	kicker.target = CENTRE
	_chain = [0, 0]
	_possession_team = -1
	_give_ball(kicker)
	_restart_tick = tick
	_emit(MatchEvent.Kind.KICKOFF, kicker.id)


## Changes `p`'s favour by `amount` (clamped to 0-100), tallies what actually changed under `source`, and turns him
## into a Wretch, or back, when he crosses a threshold.
func _add_favour(p: PlayerState, amount: float, source: FavourSource) -> void:
	if p.is_wretch and source == FavourSource.LOST_BALL:
		favour_skipped[p.team][source] += amount  # the Eye only watches whether a Wretch redeems
		return
	var before := p.favour
	p.favour = clampf(before + amount, 0.0, 100.0)
	var applied := p.favour - before
	if applied > 0.0:
		favour_gained[p.team][source] += applied
	else:
		favour_lost[p.team][source] += applied
	if not p.is_wretch and p.favour <= _balance.wretch_threshold:
		p.wretch_part = _rng.randi_range(PlayerState.WretchPart.HEAD, PlayerState.WretchPart.LEGS) \
				as PlayerState.WretchPart
		# TODO: seal his skills once skills exist.
		_emit(MatchEvent.Kind.WRETCHED, p.id, {"part": p.wretch_part})
		_lose_grace(p)
	elif p.is_wretch and p.favour >= _balance.redeem_threshold:
		p.wretch_part = PlayerState.WretchPart.NONE
		_emit(MatchEvent.Kind.REDEEMED, p.id)


## Called every tick: on-pitch players whose drift interval (wretch_drift_seconds for a Wretch, favour_drift_seconds
## otherwise) is up move favour_drift_amount back toward neutral.
func _drift_favour() -> void:
	for t in 2:
		for id: int in _on_pitch_ids[t]:
			var p := players[id]
			var every := _wretch_drift_ticks if p.is_wretch else _favour_drift_ticks
			if every <= 0 or tick % every != 0:
				continue
			var drifted := move_toward(p.favour, PlayerState.FAVOUR_NEUTRAL, _balance.favour_drift_amount)
			_add_favour(p, drifted - p.favour, FavourSource.DRIFT)


## Points the pupils at the pupil_count most-favoured eligible players: on the pitch, not a Wretch, above neutral
## favour. On a tie the player already Graced keeps his pupil, then an _rng roll decides, then id. Pupils with nobody
## eligible wander.
func _retarget_pupils() -> void:
	var candidates: Array[PlayerState] = []
	var roll := {}
	for t in 2:
		for id: int in _on_pitch_ids[t]:
			var p := players[id]
			if not p.is_wretch and p.favour > PlayerState.FAVOUR_NEUTRAL:
				candidates.append(p)
				roll[id] = _rng.randi()
	candidates.sort_custom(func(a: PlayerState, b: PlayerState) -> bool:
		if a.favour != b.favour:
			return a.favour > b.favour
		if a.is_graced != b.is_graced:
			return a.is_graced
		if roll[a.id] != roll[b.id]:
			return roll[a.id] < roll[b.id]
		return a.id < b.id)
	var chosen := {}
	for i in mini(_balance.pupil_count, candidates.size()):
		chosen[candidates[i].id] = true
	for t in 2:
		for id: int in _on_pitch_ids[t]:
			_set_graced(players[id], chosen.has(id))
	_update_split()


## Grace on or off, with a GRACED/UNGRACED event when it changes. Call _update_split() afterwards.
func _set_graced(p: PlayerState, on: bool) -> void:
	if p.is_graced == on:
		return
	p.is_graced = on
	_emit(MatchEvent.Kind.GRACED if on else MatchEvent.Kind.UNGRACED, p.id)


## A Graced player who becomes a Wretch or is sent off loses his pupil at once; it wanders until the next retarget.
func _lose_grace(p: PlayerState) -> void:
	if p.is_graced:
		_set_graced(p, false)
		_update_split()


## Recounts the pupils on each team and retargets the tilt when the difference changes.
func _update_split() -> void:
	var count: Array[int] = [0, 0]
	for t in 2:
		for id: int in _on_pitch_ids[t]:
			count[t] += int(players[id].is_graced)
	if count == _pupils:
		return
	_pupils = count
	_emit(MatchEvent.Kind.PUPILS_CHANGED, -1, {"home": count[0], "away": count[1]})
	var target := count[0] - count[1]
	if target != _tilt_target:
		_tilt_target = target
		_tilt_rate = absf(target - tilt) / _tilt_lag_ticks
		_emit(MatchEvent.Kind.TILT_CHANGED, -1, {"target": target})


## Off-pitch spot number `slot` along `team`'s bench, just outside the touchline.
func _bench_spot(team: int, slot: int) -> Vector2:
	var x := BENCH_X_START + slot * BENCH_X_STEP
	return Vector2(x if team == 0 else PITCH_SIZE.x - x, BENCH_Y)


func _rebuild_on_pitch() -> void:
	for t in 2:
		var ids := PackedInt32Array()
		for p in players:
			if p.team == t and p.on_pitch:
				ids.append(p.id)
		_on_pitch_ids[t] = ids


func _emit(kind: MatchEvent.Kind, player_id: int = -1, data: Dictionary = {}) -> void:
	_events.append(MatchEvent.new(kind, tick, player_id, data))


## Mirrors between world coordinates and `team`'s attack frame (own goal at x = 0). Self-inverse.
func _to_frame(team: int, v: Vector2) -> Vector2:
	return v if attack_dir(team) > 0.0 else Vector2(PITCH_SIZE.x - v.x, v.y)


func _goal_for(team: int) -> Vector2:
	return _to_frame(team, Vector2(PITCH_SIZE.x, CENTRE.y))


func _nearest(team: int, pos: Vector2, include_keeper: bool) -> int:
	var best_id := -1
	var best_d := INF
	for id: int in _on_pitch_ids[team]:
		var p := players[id]
		if p.is_keeper and not include_keeper:
			continue
		var d := p.position.distance_squared_to(pos)
		if d < best_d:
			best_d = d
			best_id = id
	return best_id


func _nearest_opponent_dist(team: int, pos: Vector2) -> float:
	var id := _nearest(1 - team, pos, true)
	return INF if id < 0 else players[id].position.distance_to(pos)


## Distance from the pass lane `from` (release point) -> `to` to the nearest opponent who can contest it. Opponents
## beside or behind the release point are ignored, matching the release-tick contest in _update_ball().
func _lane_clearance(team: int, from: Vector2, to: Vector2) -> float:
	var best := INF
	for id: int in _on_pitch_ids[1 - team]:
		var q := players[id].position
		if _ahead_of_release(q, from, to):
			best = minf(best, q.distance_to(Geometry2D.get_closest_point_to_segment(q, from, to)))
	return best


## True if `q` projects ahead of the release point `from` along the pass toward `to` (t > 0 on the segment).
func _ahead_of_release(q: Vector2, from: Vector2, to: Vector2) -> bool:
	return (q - from).dot(to - from) > 0.0


func _most_advanced(team: int) -> int:
	var best_id := -1
	var best_x := -INF
	for id: int in _on_pitch_ids[team]:
		if players[id].home_position.x > best_x:
			best_x = players[id].home_position.x
			best_id = id
	return best_id


func _keeper_of(team: int) -> PlayerState:
	for id: int in _on_pitch_ids[team]:
		if players[id].is_keeper:
			return players[id]
	return players[_on_pitch_ids[team][0]]


func _attr_ratio(p: PlayerState, a: PlayerState.Attr) -> float:
	return p.attr(a) / PlayerState.ATTR_AVERAGE


func _noise() -> float:
	return _rng.randf() * _balance.decision_noise
