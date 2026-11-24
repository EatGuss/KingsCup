extends SceneTree
## Headless smoke test for the match view. Builds the same node tree as view/match/match_view.tscn in code, presses
## the Input Map keys, and plays a whole match at 4x with the overlay drawing every frame. Exit code 1 on failure.
## godot_console --headless --fixed-fps 60 --script res://tests/view_smoke.gd

const MAX_MATCH_FRAMES: int = 3900  # 960 ticks plus up to ~50 of stoppage, at 4x and 60 fps: 3.75 frames a tick
const PAUSED_FRAMES: int = 30

var _view: MatchView
var _overlay: Node2D
var _frame: int = 0
var _restart_frame: int = -1
var _failed: bool = false


func _initialize() -> void:
	_view = MatchView.new()
	_overlay = load("res://view/match/debug_overlay.gd").new()
	_overlay.name = "DebugOverlay"
	var hud := CanvasLayer.new()
	hud.name = "HUD"
	var label := Label.new()
	label.name = "Label"
	hud.add_child(label)
	_view.add_child(_overlay)
	_view.add_child(hud)
	root.add_child(_view)


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame == 1:
		_press(KEY_3)
		_check_corners()
	if _restart_frame < 0:
		var downhill := _view.sim.downhill_x()
		if absf(downhill) > 0.05:  # the end the ball rolls toward sits lower on screen
			# The drawn angle lags the sim (and is on the old side just after halftime): check where it's heading.
			var t := _view.pitch_transform(_view.target_tilt_angle())
			var drop := (t * _view.to_screen(Vector2(MatchSim.PITCH_SIZE.x, 0.0))).y - (t * _view.to_screen(Vector2.ZERO)).y
			_check(signf(drop) == signf(downhill), "pitch tilts the wrong way: downhill %+.2f, +x end drop %+.1f px"
					% [downhill, drop])
		if not _view.sim.is_finished() and _frame < MAX_MATCH_FRAMES:
			return false
		_check(_view.sim.is_finished(), "match not finished after %d frames at 4x" % _frame)
		var old_seed := _view.match_seed
		_press(KEY_SPACE)
		_press(KEY_R)
		_press(KEY_N)
		_press(KEY_N)
		_check(_view.match_seed == old_seed + 1, "R did not restart with seed + 1")
		_restart_frame = _frame
		return false
	if _frame < _restart_frame + PAUSED_FRAMES:
		return false
	_check(_view.sim.tick == 2, "expected tick 2 after two N presses while paused, got %d" % _view.sim.tick)
	_press(KEY_F1)
	_check(not _overlay.visible, "F1 did not hide the overlay")
	print("view smoke: FAIL" if _failed else "view smoke: OK")
	quit(1 if _failed else 0)
	return true


## At full tilt either way, all four pitch corners (where a ball on a corner flag sits) are inside the viewport.
func _check_corners() -> void:
	var screen := Rect2(0.0, 0.0, ProjectSettings.get_setting("display/window/size/viewport_width"),
			ProjectSettings.get_setting("display/window/size/viewport_height"))
	var size := MatchSim.PITCH_SIZE
	for angle: float in [deg_to_rad(MatchView.MAX_TILT_DEGREES), -deg_to_rad(MatchView.MAX_TILT_DEGREES)]:
		var t := _view.pitch_transform(angle)
		for corner: Vector2 in [Vector2.ZERO, Vector2(size.x, 0.0), Vector2(0.0, size.y), size]:
			var at := t * _view.to_screen(corner)
			_check(screen.has_point(at), "corner %s at %+.0f deg is off screen at %s" % [corner, rad_to_deg(angle), at])


func _press(key: Key) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = key
	e.pressed = true
	root.push_input(e)


func _check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL: " + message)
		_failed = true
