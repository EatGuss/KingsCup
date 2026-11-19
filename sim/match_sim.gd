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
# shortcut: bench parked in fixed spots just off the touchline; the view will own dugout placement.
const BENCH_Y: float = -5.0
const BENCH_X_START: float = 30.0
const BENCH_X_STEP: float = 3.0

var tick: int = 0
var score: Array[int] = [0, 0]
## Every player in the match, starters and bench. Index == id; built once and never reordered.
var players: Array[PlayerState] = []
var ball: BallState = BallState.new()
## The holder's options this tick, for the debug overlay. Read-only; {} when nobody holds the ball.
## Keys: holder, choice, pass_targets {id: score}, plus shoot and dribble when they were options.
var last_decision: Dictionary = {}

var _balance: BalanceData
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _events: Array[MatchEvent] = []
var _on_pitch_ids: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array()]
var _first_kickoff_team: int = 0
var _restart_tick: int = -1
var _possession_team: int = -1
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
	_rng.seed = match_seed
	for team in 2:
		for i in SQUAD_SIZE:
			var p := PlayerState.new(players.size(), team)
			if i < STARTERS:
				p.on_pitch = true
				p.is_keeper = i == 0
				p.home_position = FORMATION_442[i]
			else:
				var x := BENCH_X_START + (i - STARTERS) * BENCH_X_STEP
				p.position = Vector2(x if team == 0 else PITCH_SIZE.x - x, BENCH_Y)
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


## +1 if `team` attacks towards x = 105 this half, -1 if towards x = 0.
func attack_dir(team: int) -> float:
	var first_half := 1.0 if team == 0 else -1.0
	return first_half if tick < SimTime.HALFTIME_TICK else -first_half


func _decide() -> void:
	_dribbler_id = -1
	if ball.holder_id < 0:
		return
	var b := _balance
	var h := players[ball.holder_id]
	var goal_dist := h.position.distance_to(_goal_for(h.team))

	var shoot := -INF
	if goal_dist <= b.shoot_range:
		shoot = b.w_shoot * (1.0 - goal_dist / b.shoot_range) * _attr_ratio(h, PlayerState.Attr.FINISHING) + _noise()
	var dribble := -INF
	if not h.is_keeper:
		var space := _nearest_opponent_dist(h.team, h.position)
		dribble = b.w_dribble_space * clampf(space / b.dribble_space_norm, 0.0, 1.0) + _noise()

	var pass_targets := {}
	var best_pass := -INF
	var pass_to := -1
	var pass_range := b.pass_max_range * _attr_ratio(h, PlayerState.Attr.VISION)
	var h_x := _to_frame(h.team, h.position).x
	for id: int in _on_pitch_ids[h.team]:
		var t := players[id]
		if id == h.id or h.position.distance_to(t.position) > pass_range:
			continue
		var progress := (_to_frame(t.team, t.position).x - h_x) / b.pass_max_range
		var open_receiver := clampf(_nearest_opponent_dist(h.team, t.position) / b.openness_norm, 0.0, 1.0)
		var open_lane := clampf(_lane_clearance(h.team, h.position, t.position) / b.lane_norm, 0.0, 1.0)
		var s := b.w_pass_progress * progress \
				+ b.w_pass_openness * open_receiver * open_lane * _attr_ratio(h, PlayerState.Attr.PASSING) \
				+ _noise()
		pass_targets[id] = s
		if s > best_pass:
			best_pass = s
			pass_to = id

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
	last_decision = {"holder": h.id, "choice": choice, "pass_targets": pass_targets}
	if shoot > -INF:
		last_decision["shoot"] = shoot
	if dribble > -INF:
		last_decision["dribble"] = dribble

	match choice:
		"pass":
			_pass(h, players[pass_to])
		"shoot":
			_shoot(h, goal_dist)
		"dribble":
			_dribbler_id = h.id


func _pass(h: PlayerState, t: PlayerState) -> void:
	_emit(MatchEvent.Kind.PASS, h.id, {"to": t.id, "distance": h.position.distance_to(t.position)})
	_passer_id = h.id
	_pass_receiver_id = t.id
	_pass_origin = h.position
	_pass_ticks_held = tick - _held_since_tick
	_release_tick = tick
	ball.holder_id = -1
	ball.last_touch_team = h.team
	ball.position = h.position
	ball.velocity = h.position.direction_to(t.position) * _balance.pass_speed


func _shoot(h: PlayerState, dist: float) -> void:
	var b := _balance
	var on_target := _rng.randf() < b.shot_on_target_base * _attr_ratio(h, PlayerState.Attr.FINISHING)
	var goal := on_target and _rng.randf() < b.shot_beat_keeper_base * (1.0 - dist / b.shoot_range)
	_emit(MatchEvent.Kind.SHOT, h.id, {"goal": goal, "on_target": on_target, "distance": dist})
	if goal:
		var assist := _last_complete_passer if _last_complete_receiver == h.id else -1
		_emit(MatchEvent.Kind.GOAL, h.id, {"chain": _chain[h.team], "assist_id": assist})
		score[h.team] += 1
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
	for t in 2:
		for id: int in _on_pitch_ids[t]:
			var p := players[id]
			if id == _dribbler_id:
				p.target = _goal_for(t)
			elif id == press_id:
				p.target = holder.position
			elif id == chase_ids[t]:
				p.target = ball.position
			else:
				p.target = _shape_target(p)
			var before := p.position
			p.position = p.position.move_toward(p.target, _move_speed(p))
			p.velocity = p.position - before


## Formation slot shifted towards the ball, pushed up when the team has possession, in world coordinates.
func _shape_target(p: PlayerState) -> Vector2:
	var b := _balance
	var k := b.keeper_shift_factor if p.is_keeper else 1.0
	var ball_frame := _to_frame(p.team, ball.position)
	var slot := p.home_position
	slot.x += (ball_frame.x - CENTRE.x) * b.shift_x * k
	slot.y += (ball_frame.y - CENTRE.y) * b.shift_y * k
	if p.team == _possession_team and not p.is_keeper:
		slot.x += b.possession_push
	return _to_frame(p.team, slot.clamp(Vector2.ZERO, PITCH_SIZE))


## Metres per tick for `p` this tick. The single place tilt will act on players.
func _move_speed(p: PlayerState) -> float:
	var b := _balance
	var speed := lerpf(b.player_speed_min, b.player_speed_max, p.attr(PlayerState.Attr.PACE) / 100.0)
	if p.id == ball.holder_id:
		speed *= b.dribble_speed_factor
	return speed


func _resolve_tackle() -> void:
	if _dribbler_id < 0 or ball.holder_id != _dribbler_id:
		return
	var h := players[_dribbler_id]
	var tackler_id := _nearest(1 - h.team, h.position, true)
	if tackler_id < 0:
		return
	var tk := players[tackler_id]
	if tk.position.distance_to(h.position) > _balance.tackle_range:
		return
	var resist := (h.attr(PlayerState.Attr.STRENGTH) + h.attr(PlayerState.Attr.PACE)) / 2.0
	var won := _rng.randf() < _balance.tackle_base_chance * tk.attr(PlayerState.Attr.TACKLING) / resist
	_emit(MatchEvent.Kind.TACKLE, tk.id, {"won": won})
	if won:
		_give_ball(tk)


## Moves the ball one tick: glued to the holder, or rolling loose and contested.
## The single place tilt will act on the ball.
func _update_ball() -> void:
	if ball.holder_id >= 0:
		var h := players[ball.holder_id]
		ball.position = h.position
		ball.velocity = h.velocity
		return
	var from := ball.position
	ball.position += ball.velocity
	ball.velocity *= _balance.ball_friction

	var winner: PlayerState = null
	var best := -INF
	for t in 2:
		for id: int in _on_pitch_ids[t]:
			if id == _passer_id and tick == _release_tick:
				continue
			var p := players[id]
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
	if kind == MatchEvent.Kind.PASS_COMPLETE:
		_chain[p.team] += 1
		_last_complete_passer = passer
		_last_complete_receiver = p.id
	_emit(kind, p.id, data)


## Puts the ball at `p`'s feet. A change of team resets the losing side's pass chain and the assist record.
func _give_ball(p: PlayerState) -> void:
	if p.team != _possession_team:
		if _possession_team >= 0:
			_chain[_possession_team] = 0
		_last_complete_passer = -1
		_last_complete_receiver = -1
		_possession_team = p.team
	ball.holder_id = p.id
	ball.last_touch_team = p.team
	ball.position = p.position
	ball.velocity = p.velocity
	_held_since_tick = tick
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


func _lane_clearance(team: int, from: Vector2, to: Vector2) -> float:
	var best := INF
	for id: int in _on_pitch_ids[1 - team]:
		var q := players[id].position
		best = minf(best, q.distance_to(Geometry2D.get_closest_point_to_segment(q, from, to)))
	return best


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
