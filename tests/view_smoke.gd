extends SceneTree
## Headless smoke test for the match view. Builds the same node tree as view/match/match_view.tscn in code, presses
## the Input Map keys, clicks the player panel, and plays a whole match at 4x with the overlay drawing every frame.
## Exit code 1 on failure.
## godot_console --headless --fixed-fps 60 --script res://tests/view_smoke.gd

const MAX_MATCH_FRAMES: int = 3900  # 960 ticks plus up to ~50 of stoppage, at 4x and 60 fps: 3.75 frames a tick
const PAUSED_FRAMES: int = 30

var _view: MatchView
var _overlay: Node2D
var _frame: int = 0
var _restart_frame: int = -1
var _failed: bool = false
var _halftime_pauses: int = 0
var _shout_clicked: bool = false


func _initialize() -> void:
	_view = MatchView.new()
	_view.season_mode = false  # a standalone match; tests/season_smoke.gd covers the season screens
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
		_check_background()
	if _restart_frame < 0:
		var downhill := _view.sim.downhill_x()
		if absf(downhill) > 0.05:  # the end the ball rolls toward is drawn wider and lower
			# The drawn keystone lags the sim (and is on the old side just after halftime): check where it's heading.
			var k := _view.target_keystone()
			var down := _goal_line(MatchSim.PITCH_SIZE.x if downhill > 0.0 else 0.0, k)
			var up := _goal_line(0.0 if downhill > 0.0 else MatchSim.PITCH_SIZE.x, k)
			_check(down.x > up.x and down.y > up.y, ("pitch tilts the wrong way: downhill %+.2f, downhill goal line %.1f px"
					+ " long centred at y %.1f, raised one %.1f px at y %.1f") % [downhill, down.x, down.y, up.x, up.y])
		var hud := (_view.get_node("HUD/Label") as Label).get_global_rect()
		_check(Rect2(Vector2.ZERO, MatchView.PITCH_AREA).encloses(hud) and not hud.intersects(_view.shout_bar.get_global_rect()),
				"HUD line at %s leaves the pitch area or meets the shout strip" % hud)
		if _view.is_paused():  # only the view's own halftime pause happens during the match
			_halftime_pauses += 1
			_check(_view.sim.attack_dir(0) < 0.0, "view paused at tick %d, not at halftime" % _view.sim.tick)
			_check(_view.audio.crowd.playing, "the crowd loop is off at halftime")
			_check_halftime_sub()
			_press(KEY_SPACE)
		if not _shout_clicked and _view.sim.can_fire_shout(0, 0):
			_check_shout_click()
		if not _view.sim.is_finished() and _frame < MAX_MATCH_FRAMES:
			return false
		_check(_view.sim.is_finished(), "match not finished after %d frames at 4x" % _frame)
		_check(_halftime_pauses == 1, "view paused %d times during the match, expected once at halftime" % _halftime_pauses)
		_check(_shout_clicked, "home never had a shout to click")
		_check(_view.sim.subs_made(0) == 1 and _view.sim.windows_used(0) == 0,
				"the halftime substitution made %d subs in %d windows, expected 1 in the free window" % [
				_view.sim.subs_made(0), _view.sim.windows_used(0)])
		_check_match_audio()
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
	var frame := _view.beam_frame(0)
	_view._process(MatchView.BEAM_FRAME_SECONDS * 1.5)  # 1-2 frames of real time, still paused
	_check(_view.beam_frame(0) != frame and _view.sim.tick == 2, "the Grace beam didn't run on real time while paused")
	_check(_view.beam_frame(1) == (_view.beam_frame(0) + 1) % MatchView.BEAM_FRAMES, "beams aren't offset by id")
	_press(KEY_F1)
	_check(not _overlay.visible, "F1 did not hide the overlay")
	_check_gap_and_mute()
	# --fixed-fps outruns the audio clock, so sounds are still playing here: stop them (by freeing the view) and give the
	# audio thread real time to drop their playbacks, or they're reported as leaked at exit.
	_view.free()
	OS.delay_msec(100)
	print("view smoke: FAIL" if _failed else "view smoke: OK")
	quit(1 if _failed else 0)
	return true


## At full time: the long whistle went at kick-off, halftime and full time, the roar once per goal, the everyday sounds
## at all; the crowd has stopped.
func _check_match_audio() -> void:
	var played := _view.audio.played
	var goals: int = _view.sim.score[0] + _view.sim.score[1]
	_check(played.get("whistle_long", 0) == 3, "the long whistle played %d times, expected 3" % played.get("whistle_long", 0))
	_check(played.get("goal", 0) == goals, "the goal roar played %d times for %d goals" % [played.get("goal", 0), goals])
	_check(played.get("kick", 0) > 0 and played.get("tackle", 0) > 0, "no kick or no tackle sound in a whole match: %s" % played)
	_check(not _view.audio.crowd.playing, "the crowd loop is still on after full time")


## Two kicks handed over in one frame play once (the retrigger gap); M mutes the master bus and says so on the HUD, and
## M again unmutes it.
func _check_gap_and_mute() -> void:
	var audio := _view.audio
	var kicks: int = audio.played.get("kick", 0)
	var two: Array[MatchEvent] = [MatchEvent.new(MatchEvent.Kind.PASS, 0), MatchEvent.new(MatchEvent.Kind.SHOT, 0)]
	audio.play_events(two)
	_check(audio.played.get("kick", 0) == kicks + 1, "two kicks in one frame played %d times, expected once" % [
			audio.played.get("kick", 0) - kicks])
	_press(KEY_M)
	_view._process(0.0)
	_check(AudioServer.is_bus_mute(MatchAudio.MASTER_BUS) and (_view.get_node("HUD/Label") as Label).text.ends_with("muted"),
			"M didn't mute, or the HUD doesn't say so")
	_press(KEY_M)
	_view._process(0.0)
	_check(not AudioServer.is_bus_mute(MatchAudio.MASTER_BUS) and not (_view.get_node("HUD/Label") as Label).text.ends_with("muted"),
			"a second M didn't unmute")


## A real click on the shout strip's first button fires it: proves the click reaches it in its own coordinates.
func _check_shout_click() -> void:
	_shout_clicked = true
	var sim := _view.sim
	var before := sim.active_shouts.size()
	_click(_view.shout_bar.position + _view.shout_bar.shout_rect(0).get_center())
	_check(not sim.can_fire_shout(0, 0) and sim.active_shouts.size() == before + 1,
			"clicking the first shout button at tick %d didn't fire it" % sim.tick)


## At the halftime pause, real clicks on the panel: open the bench and close it with Esc (nothing queued), then open it
## again and pick the first bench player (one queued). It goes on in the free halftime window once play resumes.
func _check_halftime_sub() -> void:
	var panel := _view.panel
	var row := 0
	while not panel.card_player(row).on_pitch:
		row += 1
	var card := panel.position + panel.card_rect(row).get_center()
	_click(card)
	_check(panel.is_choosing(), "clicking card %d didn't open the bench" % row)
	_press(KEY_ESCAPE)
	_check(not panel.is_choosing() and _view.sim.queued_substitutions(0).is_empty(), "Esc didn't close the bench untouched")
	_click(card)
	_click(panel.position + panel.bench_rect(1).get_center())  # the open bench row's first player
	_check(not panel.is_choosing() and _view.sim.queued_substitutions(0).size() == 1,
			"picking a bench player didn't queue a substitution")


## At full tilt either way, all four projected pitch corners (where a ball on a corner flag sits) are inside the pitch
## area with 4 px to spare, clear of the bar.
func _check_corners() -> void:
	var screen := Rect2(Vector2.ZERO, MatchView.PITCH_AREA).grow(-4.0)
	var size := MatchSim.PITCH_SIZE
	for k: float in [MatchView.KEYSTONE_MAX, -MatchView.KEYSTONE_MAX]:
		for corner: Vector2 in [Vector2.ZERO, Vector2(size.x, 0.0), Vector2(0.0, size.y), size]:
			var at := _view.project(corner, k)
			_check(screen.has_point(at), "corner %s at keystone %+.2f is off screen at %s" % [corner, k, at])


## The background's big flame goes on the raised end, the one drawn shorter (and dark in the slope shading), and a band
## either side of the switch holds the state so a hovering tilt doesn't strobe.
func _check_background() -> void:
	var k := MatchView.KEYSTONE_MAX
	var neutral := MatchView.Background.NEUTRAL
	var left := MatchView.Background.FLAME_LEFT
	var raised_left := _goal_line(0.0, k).x < _goal_line(MatchSim.PITCH_SIZE.x, k).x
	_check(raised_left and MatchView.background_for(k, neutral) == left, "big flame not on the raised end at keystone +")
	raised_left = _goal_line(0.0, -k).x < _goal_line(MatchSim.PITCH_SIZE.x, -k).x
	_check(not raised_left and MatchView.background_for(-k, neutral) == MatchView.Background.FLAME_RIGHT,
			"big flame not on the raised end at keystone -")
	_check(MatchView.background_for(0.2 * k, neutral) == neutral and MatchView.background_for(0.2 * k, left) == left
			and MatchView.background_for(0.1 * k, left) == neutral, "the background doesn't hold its state in the band")


## The goal line at pitch x `x`, projected at `keystone`: Vector2(its length in px, its centre's y).
func _goal_line(x: float, keystone: float) -> Vector2:
	var top := _view.project(Vector2(x, 0.0), keystone)
	var bottom := _view.project(Vector2(x, MatchSim.PITCH_SIZE.y), keystone)
	return Vector2(bottom.y - top.y, (top.y + bottom.y) / 2.0)


## A left click (press and release) at `at`, in viewport coordinates.
func _click(at: Vector2) -> void:
	for down: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = at
		e.global_position = at
		root.push_input(e, true)


func _press(key: Key) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = key
	e.keycode = key  # built-in actions such as ui_cancel match the keycode, the project's the physical key
	e.pressed = true
	root.push_input(e)


func _check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL: " + message)
		_failed = true
