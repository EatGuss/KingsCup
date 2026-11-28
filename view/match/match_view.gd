class_name MatchView
extends Node2D
## Plays a MatchSim on screen with circles, interpolating between ticks. Reads sim state; its only writes are the
## manager's inputs (fire_shout, substitutions), from the keys and the PlayerPanel.
## In season mode (the game) it hosts the SeasonFlow screens and plays the matches they hand it with play_match(); with
## season_mode off (set before it enters the tree) it plays a standalone match, as the view smoke test does.
## Keys (Input Map): Space pause, N step one tick while paused, 1/2/3 = 1x/2x/4x, R restart with seed + 1 (standalone
## only), Q/W/E fire your shouts in slots 1-3. ShoutAI manages the other side. The view pauses itself at halftime.
## The DebugOverlay child toggles itself with F1.
## The pitch fills PITCH_AREA at the top; the PlayerPanel bar runs along the bottom, and the ShoutBar strip and HUD line
## overlay the pitch area's top corners (all created here, on the HUD layer).
## The whole node (pitch, players, ball, overlay) tilts with the sim; the HUD and the GOAL!/restart text stay level.

const DEFAULT_SEED: int = 42
const TICK_LENGTH: float = 1.0 / SimTime.TICK_RATE
## After a long frame hitch, skip ahead instead of running a burst of ticks.
const MAX_TICKS_PER_FRAME: int = 8
const SPEED_ACTIONS: Dictionary = {"speed_1x": 1, "speed_2x": 2, "speed_4x": 4}
const SHOUT_ACTIONS: Array[String] = ["shout_1", "shout_2", "shout_3"]  # by loadout slot
# shortcut: fixed managers until club select exists.
const MANAGER_PATHS: Array[String] = ["res://data/managers/orc.tres", "res://data/managers/elf.tres"]
## The top part of the 640x360 viewport that holds the pitch, the HUD line and the shout strip; the bar takes the rest.
const PITCH_AREA: Vector2 = Vector2(640.0, 312.0)
const BAR_HEIGHT: float = 48.0
## The largest two-decimal scale that fits the pitch rotated by MAX_TILT_DEGREES into PITCH_AREA with 4 px to spare:
## at 10 deg its bounding box is 115.21 x 85.20 m, and (312 - 8) / 85.20 = 3.568 (the width allows 5.49).
const PX_PER_M: float = 3.56
## Shading across a tilted pitch so it reads as a slope: black at the raised end, white at the downhill end, at these
## opacities at full tilt (scaled like the tilt angle), clear in the middle; under the lines so they stay sharp.
const SLOPE_SHADE_DARK: float = 0.25
const SLOPE_SHADE_LIGHT: float = 0.12
const HUD_FONT_SIZE: int = 10
# Placeholder look until sprites exist: sizes in pixels, pitch markings in metres.
const PLAYER_RADIUS: float = 4.0
const BALL_RADIUS: float = 1.5
const CENTRE_CIRCLE_RADIUS: float = 9.15
const BOX_SIZE: Vector2 = Vector2(16.5, 40.32)
const SIX_YARD_SIZE: Vector2 = Vector2(5.5, 18.32)
const GOAL_SIZE: Vector2 = Vector2(2.0, 7.32)
const GRASS_COLOR: Color = Color("2f6b34")
const LINE_COLOR: Color = Color(1.0, 1.0, 1.0, 0.8)
const TEAM_COLORS: Array[Color] = [Color("d94a3d"), Color("3d6fd9")]
const KEEPER_COLORS: Array[Color] = [Color("f2b33d"), Color("3dd9c4")]
const RESTART_LABELS: Array[String] = ["", "Kick-off", "Throw-in", "Goal kick", "Corner", "Free kick"]  # by RestartKind
const GOAL_FONT_SIZE: int = 48
const LABEL_FONT_SIZE: int = 10
const BANNER_COLOR: Color = Color(1.0, 0.9, 0.3)
## Pitch rotation at full tilt (one team holding every pupil), with the downhill end lower on screen.
const MAX_TILT_DEGREES: float = 10.0
## Time constant, in real seconds, of the drawn tilt chasing the sim's; it hides the 4 Hz tick steps.
const TILT_SMOOTH_SECONDS: float = 0.15

## Emitted once when the match handed to play_match() reaches full time.
signal match_finished
## Emitted after every tick the view plays, so the season can observe the match.
signal tick_advanced

## Set before the view enters the tree: true runs the season screens, false a standalone match.
var season_mode: bool = true
## The match on screen, or null before the season's first match.
var sim: MatchSim
var match_seed: int = DEFAULT_SEED
## The side you manage: its shouts on Q/W/E and its players on the panel. The other side is ShoutAI's.
var player_team: int = 0
## The players' names by id, or empty (a standalone match has none).
var player_names: PackedStringArray = PackedStringArray()
## Your player panel (the bottom bar) and shout strip (the pitch's top-left), created in _ready() on the HUD layer.
var panel: PlayerPanel
var shout_bar: ShoutBar
## The season screens (season mode only), created in _ready() on a layer above the HUD.
var flow: SeasonFlow

var _balance: BalanceData
var _speed: int = 1
var _paused: bool = false
var _acc: float = 0.0
var _alpha: float = 1.0
var _origin: Vector2
# Positions at the previous and current tick, indexed by player id (sim.players index == id, never reordered).
var _prev: PackedVector2Array
var _curr: PackedVector2Array
var _prev_ball: Vector2
var _curr_ball: Vector2
## The GOAL! banner shows until sim.tick passes this: the goal's pause.
var _goal_until_tick: int = -1
## The pitch rotation drawn this frame, in radians; eases toward target_tilt_angle().
var _tilt_angle: float = 0.0
var _managers: Array[ManagerData] = []
## The two sides' names for the HUD, home first.
var _team_names: PackedStringArray = PackedStringArray(["Home", "Away"])
var _finish_reported: bool = false

@onready var _hud: Label = $HUD/Label


func _ready() -> void:
	_balance = load("res://data/balance.tres") as BalanceData
	for path in MANAGER_PATHS:
		_managers.append(load(path) as ManagerData)
	_origin = (PITCH_AREA - MatchSim.PITCH_SIZE * PX_PER_M) / 2.0
	shout_bar = ShoutBar.new()
	shout_bar.view = self
	shout_bar.balance = _balance
	$HUD.add_child(shout_bar)
	# The HUD line sits top-right, right of the shout strip and clear of the bar, clipped whatever its text.
	_hud.clip_text = true
	_hud.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hud.add_theme_font_size_override("font_size", HUD_FONT_SIZE)
	_hud.position = Vector2(shout_bar.size.x + 4.0, 2.0)
	_hud.size = Vector2(PITCH_AREA.x - _hud.position.x - 4.0, HUD_FONT_SIZE + 4.0)
	panel = PlayerPanel.new()
	panel.view = self
	panel.balance = _balance
	panel.position = Vector2(0.0, PITCH_AREA.y - PlayerPanel.BAR_TOP)  # its bench row opens above the bar
	panel.size = Vector2(PITCH_AREA.x, PlayerPanel.BAR_TOP + BAR_HEIGHT)
	$HUD.add_child(panel)
	if not season_mode:
		_start(DEFAULT_SEED)
		return
	$DebugOverlay.visible = false  # the game opens clean; F1 still shows it
	var layer := CanvasLayer.new()
	layer.layer = 2  # above the HUD
	add_child(layer)
	flow = SeasonFlow.new()
	flow.view = self
	flow.balance = _balance
	layer.add_child(flow)
	flow.start(randi())  # any run can be replayed from the seed the hub shows


## Plays `match` on screen (season mode): you manage side `team`; `names` are the home and away sides' names and
## `p_player_names` the players', by id. Emits match_finished at full time.
func play_match(match: MatchSim, team: int, names: PackedStringArray, p_player_names: PackedStringArray) -> void:
	player_team = team
	_team_names = names
	player_names = p_player_names
	_paused = false  # a stray Space in the menus mustn't start the match paused
	_begin(match)


func _unhandled_input(event: InputEvent) -> void:
	if sim == null:
		return
	if event.is_action_pressed("toggle_pause"):
		_paused = not _paused
		if not _paused:
			_acc = TICK_LENGTH  # paused frames show the current tick; resume from it without jumping back
	elif event.is_action_pressed("step_tick"):
		if _paused and not sim.is_finished():
			_advance()
	elif event.is_action_pressed("restart_match"):
		if not season_mode:
			_start(match_seed + 1)
	else:
		for action: String in SPEED_ACTIONS:
			if event.is_action_pressed(action):
				_speed = SPEED_ACTIONS[action]
		for slot in SHOUT_ACTIONS.size():
			if event.is_action_pressed(SHOUT_ACTIONS[slot]):
				sim.fire_shout(player_team, slot)  # refused, changing nothing, if unaffordable or on cooldown


func _process(delta: float) -> void:
	if sim == null:
		return
	if not _paused:
		_acc += delta * _speed
		var ticks := 0
		while _acc >= TICK_LENGTH and ticks < MAX_TICKS_PER_FRAME and not sim.is_finished() and not _paused:
			_acc -= TICK_LENGTH
			_advance()
			ticks += 1
		if _acc >= TICK_LENGTH:  # capped or at full time: drop the leftover
			_acc = 0.0
	_alpha = 1.0 if _paused or sim.is_finished() else _acc / TICK_LENGTH
	var minute := int(sim.tick * SimTime.MATCH_SECONDS_PER_TICK / 60.0)
	var state := "FT" if sim.is_finished() else ("paused" if _paused else "%dx" % _speed)
	if season_mode:
		_hud.text = "%s %d - %d %s   %d'   pupils %d : %d   %s" % [_team_names[0], sim.score[0], sim.score[1],
			_team_names[1], minute, sim.pupils_on(0), sim.pupils_on(1), state]
	else:
		_hud.text = "%d - %d   %d'   pupils %d : %d   seed %d   %s" % [
			sim.score[0], sim.score[1], minute, sim.pupils_on(0), sim.pupils_on(1), match_seed, state]
	_tilt_angle = lerpf(target_tilt_angle(), _tilt_angle, exp(-delta / TILT_SMOOTH_SECONDS))  # real time, any speed
	transform = pitch_transform(_tilt_angle)
	queue_redraw()
	if season_mode and sim.is_finished() and not _finish_reported:
		_finish_reported = true
		match_finished.emit()


## The pitch rotation the sim's tilt asks for, in radians. downhill_x() is the tilt normalised to full tilt and signed
## toward +x; the square root makes the usual small tilts visible. Positive is clockwise on screen, so the +x end drops.
func target_tilt_angle() -> float:
	var d := sim.downhill_x()
	return deg_to_rad(MAX_TILT_DEGREES) * signf(d) * sqrt(absf(d))


## This node's transform for the pitch rotated by `angle` radians about its centre.
func pitch_transform(angle: float) -> Transform2D:
	var pivot := to_screen(MatchSim.CENTRE)
	return Transform2D(angle, pivot - pivot.rotated(angle))


## True while play is paused: by Space, or by the view itself at halftime.
func is_paused() -> bool:
	return _paused


## Pitch metres to this node's pixels.
func to_screen(m: Vector2) -> Vector2:
	return _origin + m * PX_PER_M


## Interpolated on-screen position of player `id`.
func player_screen(id: int) -> Vector2:
	return to_screen(_prev[id].lerp(_curr[id], _alpha))


## Interpolated on-screen position of the ball.
func ball_screen() -> Vector2:
	return to_screen(_prev_ball.lerp(_curr_ball, _alpha))


## A standalone match (season mode off) from `new_seed`, home managed by you.
func _start(new_seed: int) -> void:
	match_seed = new_seed
	print("--- seed %d ---" % new_seed)
	_begin(MatchSim.new(new_seed, _balance, _managers))


func _begin(match: MatchSim) -> void:
	sim = match
	_acc = 0.0
	_goal_until_tick = -1
	_finish_reported = false
	_snapshot()
	_prev = _curr
	_prev_ball = _curr_ball


func _advance() -> void:
	ShoutAI.act(sim, 1 - player_team)
	var events := sim.step()
	tick_advanced.emit()
	_prev = _curr
	_prev_ball = _curr_ball
	_snapshot()
	for e in events:
		# shortcut: stand-in event feed in the output panel; the bottom panel's feed will replace it.
		print("t%d %s #%d %s" % [e.tick, MatchEvent.Kind.keys()[e.kind], e.player_id, e.data])
		if e.kind == MatchEvent.Kind.HALFTIME or (e.kind == MatchEvent.Kind.KICKOFF and e.tick == 0):
			_prev = _curr  # players teleport to their kickoff spots: snap, don't slide (after a goal they walk back)
			_prev_ball = _curr_ball
		elif e.kind == MatchEvent.Kind.GOAL:
			_goal_until_tick = e.tick + SimTime.seconds_to_ticks(_balance.goal_pause_seconds)
		if e.kind == MatchEvent.Kind.HALFTIME:
			_paused = true  # a still pitch for halftime changes; Space resumes


func _snapshot() -> void:
	var positions := PackedVector2Array()
	for p in sim.players:
		positions.append(p.position)
	_curr = positions
	_curr_ball = sim.ball.position


func _draw() -> void:
	if sim == null:
		return
	var pitch := MatchSim.PITCH_SIZE
	draw_rect(Rect2(to_screen(Vector2.ZERO), pitch * PX_PER_M), GRASS_COLOR)
	_draw_slope_shade()
	draw_rect(Rect2(to_screen(Vector2.ZERO), pitch * PX_PER_M), LINE_COLOR, false)
	draw_line(to_screen(Vector2(MatchSim.CENTRE.x, 0.0)), to_screen(Vector2(MatchSim.CENTRE.x, pitch.y)), LINE_COLOR)
	draw_arc(to_screen(MatchSim.CENTRE), CENTRE_CIRCLE_RADIUS * PX_PER_M, 0.0, TAU, 48, LINE_COLOR)
	for end: float in [0.0, pitch.x]:
		var inward := 1.0 if end == 0.0 else -1.0
		_draw_box(end, inward, BOX_SIZE)
		_draw_box(end, inward, SIX_YARD_SIZE)
		_draw_box(end, -inward, GOAL_SIZE)  # the goal sits behind the line

	for p in sim.players:
		if not p.on_pitch:
			continue
		var at := player_screen(p.id)
		draw_circle(at, PLAYER_RADIUS, KEEPER_COLORS[p.team] if p.is_keeper else TEAM_COLORS[p.team])
		if p.id == sim.ball.holder_id:
			draw_arc(at, PLAYER_RADIUS + 1.0, 0.0, TAU, 16, Color.WHITE)
	draw_circle(ball_screen(), BALL_RADIUS, Color.WHITE)  # after the goals, so a ball in the net shows inside it

	draw_set_transform_matrix(transform.affine_inverse())  # undo the tilt: the text stays level
	var font := ThemeDB.fallback_font
	var width := pitch.x * PX_PER_M
	if sim.tick <= _goal_until_tick:
		draw_string(font, to_screen(Vector2(0.0, MatchSim.CENTRE.y)), "GOAL!", HORIZONTAL_ALIGNMENT_CENTER, width,
				GOAL_FONT_SIZE, BANNER_COLOR)
	elif sim.dead_ball:
		draw_string(font, to_screen(Vector2(0.0, pitch.y - 2.0)), RESTART_LABELS[sim.restart_kind],
				HORIZONTAL_ALIGNMENT_CENTER, width, LABEL_FONT_SIZE)


## A box centred on the goal at goal-line x `end`, `size.x` deep in direction `dir` and `size.y` wide.
## Shading that makes the tilt read as a slope rather than a crooked camera: dark toward the raised end, light toward
## the downhill one, clear across the middle, scaled by the drawn tilt. In pitch space, under the lines.
func _draw_slope_shade() -> void:
	var t := absf(_tilt_angle) / deg_to_rad(MAX_TILT_DEGREES)
	if t <= 0.0:
		return
	var raised_x := 0.0 if _tilt_angle > 0.0 else MatchSim.PITCH_SIZE.x  # a positive tilt drops the +x end
	var dark := Color(0.0, 0.0, 0.0, SLOPE_SHADE_DARK * t)
	var light := Color(1.0, 1.0, 1.0, SLOPE_SHADE_LIGHT * t)
	_shade_band(raised_x, MatchSim.CENTRE.x, dark, Color(dark, 0.0))
	_shade_band(MatchSim.CENTRE.x, MatchSim.PITCH_SIZE.x - raised_x, Color(light, 0.0), light)


## A full-width band of the pitch from x0 to x1 (metres), shading from `c0` to `c1`.
func _shade_band(x0: float, x1: float, c0: Color, c1: Color) -> void:
	var h := MatchSim.PITCH_SIZE.y
	draw_polygon(PackedVector2Array([to_screen(Vector2(x0, 0.0)), to_screen(Vector2(x1, 0.0)), to_screen(Vector2(x1, h)),
			to_screen(Vector2(x0, h))]), PackedColorArray([c0, c1, c1, c0]))


func _draw_box(end: float, dir: float, size: Vector2) -> void:
	var corner := Vector2(end, MatchSim.CENTRE.y - size.y / 2.0)
	var box := Rect2(to_screen(corner), Vector2(dir * size.x, size.y) * PX_PER_M).abs()
	draw_rect(box, LINE_COLOR, false)
