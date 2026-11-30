extends Node2D
## F1 debug overlay, drawn over the parent MatchView: each player's target, role and favour (W, the twisted part's
## letter and a ring for a Wretch; an eye over a Graced player), a ring on a holder still taking his first touch, the
## offside line of the team in possession, the defending back line, the pass aim in flight with its error, the
## holder's scored options this tick, and the tilt as an arrow pointing downhill.
## Reads sim state only.

const ROLE_LETTERS: Array[String] = ["S", "P", "R"]  # indexed by PlayerState.Role
const FONT_SIZE: int = 8
const OFFSIDE_COLOR: Color = Color(1.0, 0.9, 0.2, 0.9)
const BACK_LINE_COLOR: Color = Color(1.0, 0.55, 0.1, 0.9)
const AIM_COLOR: Color = Color(1.0, 1.0, 1.0, 0.9)
const CHOSEN_COLOR: Color = Color(0.3, 1.0, 0.3)
const OPTION_COLOR: Color = Color(0.7, 0.7, 0.7, 0.8)
const CONTROL_COLOR: Color = Color(0.3, 0.9, 1.0, 0.9)
const ERROR_COLOR: Color = Color(1.0, 0.25, 0.25, 0.9)
const FAVOUR_COLOR: Color = Color(1.0, 1.0, 1.0, 0.8)
const WRETCH_COLOR: Color = Color(0.75, 0.3, 1.0)
const GRACE_COLOR: Color = Color(1.0, 0.85, 0.3)
const TILT_COLOR: Color = Color(1.0, 0.85, 0.3, 0.9)
## Arrow length in pixels at full tilt.
const TILT_ARROW_PX: float = 40.0

@onready var _view: MatchView = get_parent() as MatchView


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_debug"):
		visible = not visible


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var sim := _view.sim
	if sim == null:
		return
	var font := ThemeDB.get_project_theme().default_font
	for p in sim.players:
		if not p.on_pitch:
			continue
		var at := _view.player_screen(p.id)
		draw_line(at, _view.to_screen(p.target), Color(MatchView.TEAM_COLORS[p.team], 0.5))
		draw_string(font, at + Vector2(4.0, -4.0), ROLE_LETTERS[p.role], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE)
		if p.id == sim.ball.holder_id and sim.tick < p.controlling_until_tick:
			draw_arc(at, MatchView.PLAYER_RADIUS + 3.0, 0.0, TAU, 16, CONTROL_COLOR)  # first touch, can't decide yet
		var favour := "%d" % roundi(p.favour)
		var favour_color := FAVOUR_COLOR
		if p.is_wretch:
			draw_arc(at, MatchView.PLAYER_RADIUS + 5.0, 0.0, TAU, 16, WRETCH_COLOR)
			favour = "W" + PlayerState.WretchPart.keys()[p.wretch_part][0] + favour
			favour_color = WRETCH_COLOR
		draw_string(font, at + Vector2(-5.0, 12.0), favour, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, favour_color)
		if p.is_graced:  # the Eye watching him
			var eye := at + Vector2(0.0, -MatchView.PLAYER_RADIUS - 5.0)
			draw_arc(eye, 2.5, 0.0, TAU, 12, GRACE_COLOR)
			draw_circle(eye, 1.0, GRACE_COLOR)

	var top := _view.to_screen(Vector2(MatchSim.CENTRE.x, 3.0))
	var tip := top + Vector2(sim.downhill_x() * TILT_ARROW_PX, 0.0)  # world x and screen x run the same way
	draw_line(top, tip, TILT_COLOR, 2.0)
	if absf(tip.x - top.x) >= 1.0:
		var back := -signf(tip.x - top.x) * 4.0
		draw_line(tip, tip + Vector2(back, -3.0), TILT_COLOR, 2.0)
		draw_line(tip, tip + Vector2(back, 3.0), TILT_COLOR, 2.0)
	draw_string(font, top + Vector2(-12.0, 12.0), "tilt %+.1f" % sim.tilt, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE,
			TILT_COLOR)

	var team := sim.possession_team()
	if team >= 0:
		var x := sim.offside_x(team)
		if sim.attack_dir(team) < 0.0:
			x = MatchSim.PITCH_SIZE.x - x  # attack frame back to world
		draw_dashed_line(_view.to_screen(Vector2(x, 0.0)), _view.to_screen(Vector2(x, MatchSim.PITCH_SIZE.y)),
				OFFSIDE_COLOR, -1.0, 4.0)
		var line: Array[Vector2] = []
		for p in sim.players:
			if p.on_pitch and p.team != team and p.is_back_line:
				line.append(_view.player_screen(p.id))
		line.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.y < b.y)
		if line.size() >= 2:
			draw_polyline(PackedVector2Array(line), BACK_LINE_COLOR)

	if sim.ball.in_flight:
		var aim := _view.to_screen(sim.ball.aim)
		draw_line(_view.ball_screen(), aim, AIM_COLOR)
		draw_arc(aim, 2.0, 0.0, TAU, 12, AIM_COLOR)
		draw_line(_view.to_screen(sim.ball.intended_aim), aim, ERROR_COLOR)  # pass error

	var d := sim.last_decision
	if d.is_empty():
		return
	var from := _view.player_screen(d["holder"])
	var scores: Dictionary = d["pass_targets"]
	var aims: Dictionary = d["pass_aims"]
	for id: int in scores:
		var color := CHOSEN_COLOR if id == d["pass_to"] else OPTION_COLOR
		var aim := _view.to_screen(aims[id])
		draw_line(from, aim, color)
		draw_string(font, aim + Vector2(3.0, 8.0), "%.2f" % scores[id], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, color)
	var y := -8.0
	for option: String in ["shoot", "dribble"]:
		var text := "%s %.2f" % [option, d[option]] if d.has(option) else option + " -"
		var color := CHOSEN_COLOR if d["choice"] == option else OPTION_COLOR
		draw_string(font, from + Vector2(6.0, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, color)
		y -= FONT_SIZE
