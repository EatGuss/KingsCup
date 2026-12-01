class_name MatchView
extends Node2D
## Plays a MatchSim on screen with circles, interpolating between ticks. Reads sim state; its only writes are the
## manager's inputs (fire_shout, substitutions), from the keys and the PlayerPanel.
## In season mode (the game) it hosts the SeasonFlow screens and plays the matches they hand it with play_match(); with
## season_mode off (set before it enters the tree) it plays a standalone match, as the view smoke test does.
## Keys (Input Map): Space pause, N step one tick while paused, 1/2/3 = 1x/2x/4x, R restart with seed + 1 (standalone
## only), Q/W/E fire your shouts in slots 1-3. ShoutAI manages the other side. The view pauses itself at halftime.
## The DebugOverlay child toggles itself with F1; the MatchAudio child plays each tick's events and mutes on M.
## The pitch fills PITCH_AREA at the top; the PlayerPanel bar runs along the bottom, and the ShoutBar strip and HUD line
## overlay the pitch area's top corners (all created here, on the HUD layer).
## The pitch tilts with the sim in perspective (project()): the downhill end drawn wider and lower, the raised end narrower
## and higher. The node never rotates; everything in pitch space, the F1 overlay included, goes through to_screen().
## Under it all, a full-screen background in screen space, its big flame on the raised end once the tilt is strong.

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
## Pixels per metre. With room for 10% keystone growth on both axes plus 4 px margins, PITCH_AREA allows
## min((640 - 8) / 115.5, (312 - 8) / 74.8) = 4.06; 4.0 makes the level pitch a whole 420 x 272 px at a whole-pixel
## origin, (110, 20).
const PX_PER_M: float = 4.0
## Shading across a tilted pitch so it reads as a slope: black at the raised end, white at the downhill end, at these
## opacities at full tilt (scaled like the keystone), clear in the middle; under the lines so they stay sharp.
const SLOPE_SHADE_DARK: float = 0.6
const SLOPE_SHADE_LIGHT: float = 0.3
# Text sizes are the theme fonts' native ones only (view/ui/pixel_theme.tres): 8 for the body font, 16 for Heading.
const HUD_FONT_SIZE: int = 8
# Placeholder look until sprites exist: sizes in pixels, pitch markings in metres.
const PLAYER_RADIUS: float = 4.0
const BALL_RADIUS: float = 1.5
const CENTRE_CIRCLE_RADIUS: float = 9.15
const CIRCLE_POINTS: int = 48
const BOX_SIZE: Vector2 = Vector2(16.5, 40.32)
const SIX_YARD_SIZE: Vector2 = Vector2(5.5, 18.32)
const GOAL_SIZE: Vector2 = Vector2(2.0, 7.32)
const GRASS_COLOR: Color = Color("2f6b34")
const LINE_COLOR: Color = Color(1.0, 1.0, 1.0, 0.8)
const TEAM_COLORS: Array[Color] = [Color("d94a3d"), Color("3d6fd9")]
const KEEPER_COLORS: Array[Color] = [Color("f2b33d"), Color("3dd9c4")]
const RESTART_LABELS: Array[String] = ["", "Kick-off", "Throw-in", "Goal kick", "Corner", "Free kick"]  # by RestartKind
## GOAL! and Full time: the Heading font at its native size, magnified GOAL_SCALE times by whole pixels.
const GOAL_FONT_SIZE: int = 16
const GOAL_SCALE: float = 3.0
const LABEL_FONT_SIZE: int = 8
const BANNER_COLOR: Color = Color(1.0, 0.9, 0.3)
## A Wretch's circle, in place of his kit colour.
const WRETCH_COLOR: Color = Color("6b3fa0")
## Banners for a red card or a Wretch, after GOAL!: their icon at BANNER_ICON_SCALE (integer only), then the text.
const BANNER_SECONDS: float = 2.0
const BANNER_FONT_SIZE: int = 16  # Heading
const BANNER_ICON_SCALE: float = 3.0
## Shout feedback: an up-arrow over each player a shout named, for this many ticks.
const SHOUT_ARROW_TICKS: int = 4
const SHOUT_ARROW_COLOR: Color = Color(1.0, 0.85, 0.3)
## Only your side's Graced players get a beam, if five at once ever swamp the pitch.
const BEAMS_PLAYER_TEAM_ONLY: bool = false
## The Grace beam's looping animation, grace_beam_0..N-1.png, a frame every BEAM_FRAME_SECONDS of real time.
const BEAM_FRAMES: int = 9
const BEAM_FRAME_SECONDS: float = 0.1
## Pixels the beam's bottom edge sits below the player's centre, in pitch space: its pool is ground he stands in front of.
const GRACE_BEAM_Y_OFFSET: float = 6.0
## The tilt in perspective. At full tilt (one team holding every pupil) the two goal lines differ in length by this share
## of the pitch's width, the downhill end's the longer.
const KEYSTONE_MAX: float = 0.10
## How far each end moves down, as a share of the width it gains (the raised end, losing width, moves up): the height cue,
## balanced against the width cue. 0.5 keeps the top touchline level.
const KEYSTONE_LIFT: float = 0.5
## The full-screen background, drawn 1:1 in screen space under the pitch: neutral, or with the big flame on the left or
## right. A flame shows from BG_FLAME_ON of full tilt (drawn) and goes below BG_FLAME_OFF, so a tilt hovering between
## them can't strobe.
enum Background { NEUTRAL, FLAME_LEFT, FLAME_RIGHT }
const BG_PATHS: Array[String] = [  # by Background
	"res://assets/sprites/pitch_bg_neutral.png", "res://assets/sprites/pitch_bg_left.png",
	"res://assets/sprites/pitch_bg_right.png",
]
const BG_FLAME_ON: float = 0.25
const BG_FLAME_OFF: float = 0.15
## Time constant, in real seconds, of the drawn tilt chasing the sim's; it hides the 4 Hz tick steps.
const TILT_SMOOTH_SECONDS: float = 0.15

## Emitted once when the match handed to play_match() reaches full time, a frame after the whistle.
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
## The match's sound, created in _ready().
var audio: MatchAudio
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
## The keystone drawn this frame, signed toward the downhill +x end; eases toward target_keystone().
var _keystone: float = 0.0
var _bg_textures: Array[Texture2D] = []
## The background showing; follows the drawn keystone.
var _bg: Background = Background.NEUTRAL
var _managers: Array[ManagerData] = []
## The two sides' names for the HUD and banners, home first.
var _team_names: PackedStringArray = PackedStringArray(["Home", "Away"])
var _finish_reported: bool = false
var _beam_textures: Array[Texture2D] = []
## Real seconds into the beam's loop, wrapped to one cycle.
var _beam_clock: float = 0.0
var _red_card_texture: Texture2D
var _wretch_icon_texture: Texture2D
## RED and WRETCHED banners waiting to show, {"text", "icon"}, front first; the front one has _banner_left real seconds.
var _banners: Array[Dictionary] = []
var _banner_left: float = 0.0
## Player id -> the last tick his shout arrow shows.
var _arrows: Dictionary = {}

@onready var _hud: Label = $HUD/Label


func _ready() -> void:
	_balance = load("res://data/balance.tres") as BalanceData
	for path in MANAGER_PATHS:
		_managers.append(load(path) as ManagerData)
	for i in BEAM_FRAMES:
		_beam_textures.append(load("res://assets/sprites/grace_beam_%d.png" % i) as Texture2D)
	_red_card_texture = load("res://assets/sprites/card_red.png") as Texture2D
	_wretch_icon_texture = load("res://assets/sprites/wretch_icon.png") as Texture2D
	for path in BG_PATHS:
		_bg_textures.append(load(path) as Texture2D)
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
	# The shout strip's backing, since a strong tilt the other way leaves bare grass under the text.
	var hud_backing := StyleBoxFlat.new()
	hud_backing.bg_color = ShoutBar.BACKING
	_hud.add_theme_stylebox_override("normal", hud_backing)
	panel = PlayerPanel.new()
	panel.view = self
	panel.balance = _balance
	panel.position = Vector2(0.0, PITCH_AREA.y - PlayerPanel.BAR_TOP)  # its bench row opens above the bar
	panel.size = Vector2(PITCH_AREA.x, PlayerPanel.BAR_TOP + BAR_HEIGHT)
	$HUD.add_child(panel)
	audio = MatchAudio.new()
	add_child(audio)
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
	if AudioServer.is_bus_mute(MatchAudio.MASTER_BUS):
		state += "   muted"
	if season_mode:
		# Scoreboard codes (ROC 1 - 0 SEL) so "paused" and "muted" fit; full names everywhere else.
		# shortcut: a club's first three letters, unique for the eight clubs; a code field on ClubData if two ever clash.
		_hud.text = "%s %d - %d %s   %d'   pupils %d : %d   %s" % [_team_names[0].left(3).to_upper(), sim.score[0],
			sim.score[1], _team_names[1].left(3).to_upper(), minute, sim.pupils_on(0), sim.pupils_on(1), state]
	else:
		_hud.text = "%d - %d   %d'   pupils %d : %d   seed %d   %s" % [
			sim.score[0], sim.score[1], minute, sim.pupils_on(0), sim.pupils_on(1), match_seed, state]
	_keystone = lerpf(target_keystone(), _keystone, exp(-delta / TILT_SMOOTH_SECONDS))  # real time, any speed
	_bg = background_for(_keystone, _bg)
	_beam_clock = fmod(_beam_clock + delta, BEAM_FRAMES * BEAM_FRAME_SECONDS)  # real time, any speed or paused
	if not _banners.is_empty() and sim.tick > _goal_until_tick:  # real time, any speed or paused; GOAL! goes first
		_banner_left -= delta
		if _banner_left <= 0.0:
			_banners.pop_front()
			_banner_left = BANNER_SECONDS
	queue_redraw()
	if season_mode and sim.is_finished() and not _finish_reported:
		_finish_reported = true
		# One frame first, so "Full time" is drawn and the web build's whistle reaches the audio graph (only once the main
		# thread yields) before the season blocks for a second or two resolving the other fixtures.
		await get_tree().process_frame
		match_finished.emit()


## The keystone the sim's tilt asks for, signed toward the downhill +x end: KEYSTONE_MAX at full tilt. downhill_x() is the
## tilt normalised to full tilt and signed toward +x; the square root makes the usual small tilts visible.
func target_keystone() -> float:
	var d := sim.downhill_x()
	return KEYSTONE_MAX * signf(d) * sqrt(absf(d))


## The background for drawn tilt `keystone` (signed toward the downhill +x end) while `current` shows: the big flame on
## the raised end, the left for a positive keystone, where the slope shading is dark; held between BG_FLAME_OFF and
## BG_FLAME_ON.
static func background_for(keystone: float, current: Background) -> Background:
	var t := absf(keystone) / KEYSTONE_MAX
	if t < BG_FLAME_OFF:
		return Background.NEUTRAL
	if t >= BG_FLAME_ON:
		return Background.FLAME_LEFT if keystone > 0.0 else Background.FLAME_RIGHT
	return current


## Pitch metres `m` to this node's pixels with the pitch tilted by `keystone` (signed toward the downhill +x end). Across
## the pitch, distances from the halfway line scale linearly along it, from 1 - |keystone|/2 at the raised goal line to
## 1 + |keystone|/2 at the downhill one, and each point moves down by KEYSTONE_LIFT of the width its line gains.
func project(m: Vector2, keystone: float) -> Vector2:
	var mid := MatchSim.CENTRE.y
	var s := 1.0 + keystone * (m.x / MatchSim.PITCH_SIZE.x - 0.5)
	return _origin + Vector2(m.x, mid + (m.y - mid) * s + KEYSTONE_LIFT * (s - 1.0) * MatchSim.PITCH_SIZE.y) * PX_PER_M


## True while play is paused: by Space, or by the view itself at halftime.
func is_paused() -> bool:
	return _paused


## The Grace beam frame player `id` shows now: the shared loop, offset by his id so the beams don't pulse in lockstep.
func beam_frame(id: int) -> int:
	return (int(_beam_clock / BEAM_FRAME_SECONDS) + id) % BEAM_FRAMES


## Pitch metres to this node's pixels, at the drawn tilt.
func to_screen(m: Vector2) -> Vector2:
	return project(m, _keystone)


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
	_banners.clear()
	_arrows.clear()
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
	audio.play_events(events)
	for e in events:
		# shortcut: stand-in event feed in the output panel; the bottom panel's feed will replace it.
		print("t%d %s #%d %s" % [e.tick, MatchEvent.Kind.keys()[e.kind], e.player_id, e.data])
		if e.kind == MatchEvent.Kind.HALFTIME or (e.kind == MatchEvent.Kind.KICKOFF and e.tick == 0):
			_prev = _curr  # players teleport to their kickoff spots: snap, don't slide (after a goal they walk back)
			_prev_ball = _curr_ball
		elif e.kind == MatchEvent.Kind.GOAL:
			_goal_until_tick = e.tick + SimTime.seconds_to_ticks(_balance.goal_pause_seconds)
		elif e.kind == MatchEvent.Kind.CARD and e.data["color"] == "red":
			_banner("RED", e.player_id, _red_card_texture)
		elif e.kind == MatchEvent.Kind.WRETCHED:
			_banner("WRETCHED", e.player_id, _wretch_icon_texture)
		elif e.kind == MatchEvent.Kind.SHOUT_FIRED:
			for id: int in e.data["targets"]:
				_arrows[id] = e.tick + SHOUT_ARROW_TICKS
		if e.kind == MatchEvent.Kind.HALFTIME:
			_paused = true  # a still pitch for halftime changes; Space resumes


## Queues a banner: `icon`, then "<what>  <club> #<shirt>" for player `id`.
func _banner(what: String, id: int, icon: Texture2D) -> void:
	var p := sim.players[id]
	if _banners.is_empty():
		_banner_left = BANNER_SECONDS
	_banners.append({"text": "%s  %s #%d" % [what, _team_names[p.team], id % MatchSim.SQUAD_SIZE + 1], "icon": icon})


func _snapshot() -> void:
	var positions := PackedVector2Array()
	for p in sim.players:
		positions.append(p.position)
	_curr = positions
	_curr_ball = sim.ball.position


func _draw() -> void:
	if sim == null:
		return
	draw_texture(_bg_textures[_bg], Vector2.ZERO)  # screen space: the node never moves
	var pitch := MatchSim.PITCH_SIZE
	var corners := _projected_rect(Vector2.ZERO, pitch)
	draw_colored_polygon(corners, GRASS_COLOR)
	_draw_slope_shade()
	draw_polyline(corners + PackedVector2Array([corners[0]]), LINE_COLOR)
	draw_line(to_screen(Vector2(MatchSim.CENTRE.x, 0.0)), to_screen(Vector2(MatchSim.CENTRE.x, pitch.y)), LINE_COLOR)
	var circle := PackedVector2Array()
	for i in CIRCLE_POINTS + 1:
		circle.append(to_screen(MatchSim.CENTRE + Vector2.from_angle(TAU * i / CIRCLE_POINTS) * CENTRE_CIRCLE_RADIUS))
	draw_polyline(circle, LINE_COLOR)
	for end: float in [0.0, pitch.x]:
		var inward := 1.0 if end == 0.0 else -1.0
		_draw_box(end, inward, BOX_SIZE)
		_draw_box(end, inward, SIX_YARD_SIZE)
		_draw_box(end, -inward, GOAL_SIZE)  # the goal sits behind the line

	# Grace beams first, behind every circle; in pitch space, so they lean with the tilt. The pool at the texture's foot
	# falls just below the player.
	for p in sim.players:
		if p.on_pitch and p.is_graced and (p.team == player_team or not BEAMS_PLAYER_TEAM_ONLY):
			var beam := _beam_textures[beam_frame(p.id)]
			draw_texture(beam, player_screen(p.id) - Vector2(beam.get_width() / 2.0, beam.get_height() - GRACE_BEAM_Y_OFFSET))
	for p in sim.players:
		if not p.on_pitch:
			continue
		var at := player_screen(p.id)
		var kit := KEEPER_COLORS[p.team] if p.is_keeper else TEAM_COLORS[p.team]
		draw_circle(at, PLAYER_RADIUS, WRETCH_COLOR if p.is_wretch else kit)
		if p.id == sim.ball.holder_id:
			draw_arc(at, PLAYER_RADIUS + 1.0, 0.0, TAU, 16, Color.WHITE)
		if sim.tick <= _arrows.get(p.id, -1):  # a shout just named him
			var base := at.y - PLAYER_RADIUS - 3.0
			draw_colored_polygon(PackedVector2Array([Vector2(at.x, base - 5.0), Vector2(at.x + 3.0, base),
					Vector2(at.x - 3.0, base)]), SHOUT_ARROW_COLOR)
	draw_circle(ball_screen(), BALL_RADIUS, Color.WHITE)  # after the goals, so a ball in the net shows inside it

	var theme := ThemeDB.get_project_theme()
	var heading := theme.get_font("font", "Heading")
	if sim.is_finished() or sim.tick <= _goal_until_tick:
		var text := "Full time" if sim.is_finished() else "GOAL!"
		var at := to_screen(MatchSim.CENTRE) / GOAL_SCALE  # its baseline on the halfway line, as before
		at.x -= heading.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, GOAL_FONT_SIZE).x / 2.0
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * GOAL_SCALE)
		draw_string(heading, at.round(), text, HORIZONTAL_ALIGNMENT_LEFT, -1, GOAL_FONT_SIZE, BANNER_COLOR)
	elif not _banners.is_empty():
		_draw_banner(heading, _banners[0])
	elif sim.dead_ball:
		draw_string(theme.default_font, to_screen(Vector2(0.0, pitch.y - 2.0)), RESTART_LABELS[sim.restart_kind],
				HORIZONTAL_ALIGNMENT_CENTER, pitch.x * PX_PER_M, LABEL_FONT_SIZE)


## A RED or WRETCHED banner across the middle of the pitch area, in screen space: its icon at BANNER_ICON_SCALE, then
## the text.
func _draw_banner(font: Font, banner: Dictionary) -> void:
	var icon: Texture2D = banner["icon"]
	var icon_size := icon.get_size() * BANNER_ICON_SCALE
	var text: String = banner["text"]
	var text_width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, BANNER_FONT_SIZE).x
	var gap := 8.0
	var centre := PITCH_AREA / 2.0
	var left := roundf(centre.x - (icon_size.x + gap + text_width) / 2.0)
	draw_texture_rect(icon, Rect2(Vector2(left, centre.y - icon_size.y / 2.0), icon_size), false)
	var baseline := centre.y + (font.get_ascent(BANNER_FONT_SIZE) - font.get_descent(BANNER_FONT_SIZE)) / 2.0
	draw_string(font, Vector2(left + icon_size.x + gap, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1, BANNER_FONT_SIZE,
			BANNER_COLOR)


## Shading that makes the tilt read as a slope rather than a crooked camera: dark toward the raised end, light toward
## the downhill one, clear across the middle, scaled by the drawn tilt. In pitch space, under the lines.
func _draw_slope_shade() -> void:
	var t := absf(_keystone) / KEYSTONE_MAX
	if t <= 0.0:
		return
	var raised_x := 0.0 if _keystone > 0.0 else MatchSim.PITCH_SIZE.x  # a positive keystone puts the downhill end at +x
	var dark := Color(0.0, 0.0, 0.0, SLOPE_SHADE_DARK * t)
	var light := Color(1.0, 1.0, 1.0, SLOPE_SHADE_LIGHT * t)
	_shade_band(raised_x, MatchSim.CENTRE.x, dark, Color(dark, 0.0))
	_shade_band(MatchSim.CENTRE.x, MatchSim.PITCH_SIZE.x - raised_x, Color(light, 0.0), light)


## A full-width band of the pitch from x0 to x1 (metres), shading from `c0` to `c1`.
func _shade_band(x0: float, x1: float, c0: Color, c1: Color) -> void:
	var h := MatchSim.PITCH_SIZE.y
	draw_polygon(PackedVector2Array([to_screen(Vector2(x0, 0.0)), to_screen(Vector2(x1, 0.0)), to_screen(Vector2(x1, h)),
			to_screen(Vector2(x0, h))]), PackedColorArray([c0, c1, c1, c0]))


## A box centred on the goal at goal-line x `end`, `size.x` deep in direction `dir` and `size.y` wide.
func _draw_box(end: float, dir: float, size: Vector2) -> void:
	var corners := _projected_rect(Vector2(end, MatchSim.CENTRE.y - size.y / 2.0), Vector2(dir * size.x, size.y))
	draw_polyline(corners + PackedVector2Array([corners[0]]), LINE_COLOR)


## The corners of the pitch-space rect at `pos` (metres) of `size`, projected, in order round it from `pos`.
func _projected_rect(pos: Vector2, size: Vector2) -> PackedVector2Array:
	return PackedVector2Array([to_screen(pos), to_screen(pos + Vector2(size.x, 0.0)), to_screen(pos + size),
			to_screen(pos + Vector2(0.0, size.y))])
