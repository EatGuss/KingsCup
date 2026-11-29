extends SceneTree
## Headless smoke test for the season screens, by keyboard only: club select, the hub, one match in the view (its
## halftime pause resumed with Space), post-match and Continue; then the rest of the season through the Season API,
## the ending screen and New run. Exit code 1 on failure.
## godot_console --headless --fixed-fps 60 --path . --script res://tests/season_smoke.gd

const MAX_FRAMES: int = 4500  # one match at 4x is about 3750 frames

var _view: MatchView
var _frame: int = 0
var _phase: String = "menus"
var _halftime_tick: int = -1
var _failed: bool = false


func _initialize() -> void:
	_view = MatchView.new()  # season mode, as in the game
	var overlay: Node2D = load("res://view/match/debug_overlay.gd").new()
	overlay.name = "DebugOverlay"
	var hud := CanvasLayer.new()
	hud.name = "HUD"
	var label := Label.new()
	label.name = "Label"
	hud.add_child(label)
	_view.add_child(overlay)
	_view.add_child(hud)
	root.add_child(_view)


func _process(_delta: float) -> bool:
	_frame += 1
	var flow := _view.flow
	if _frame > MAX_FRAMES:
		_check(false, "stuck in phase %s on screen '%s' after %d frames" % [_phase, flow.screen, _frame])
		return _finish()
	match _phase:
		"menus":
			_check(flow.screen == "club_select", "the game didn't open on club select")
			_key(KEY_DOWN)
			_key(KEY_DOWN)
			_key(KEY_ENTER)  # the third club; focus moves to the manager races
			_key(KEY_ENTER)  # the race it lands on; focus moves to Start
			_key(KEY_ENTER)  # Start
			_check(flow.screen == "hub" and flow.season.player_club == 2,
					"keyboard club select ended on '%s' with club %d" % [flow.screen, flow.season.player_club])
			_check(not _view.audio.crowd.playing, "the crowd loop is on in the menus")
			_key(KEY_ENTER)  # Play
			_check(flow.screen == "" and not flow.visible and _view.sim != null, "Play didn't start a match")
			_key(KEY_3)  # 4x
			_phase = "match"
		"match":
			if _view.is_paused():  # the view's halftime pause; Space must reach it, not a hidden button
				_halftime_tick = _view.sim.tick
				_check(_view.audio.crowd.playing, "the crowd loop is off during the match")
				_key(KEY_SPACE)
			if flow.screen == "post_match":
				var season := flow.season
				_check(_halftime_tick >= 0 and _view.sim.tick > _halftime_tick, "the halftime pause wasn't resumed")
				_check(not _view.audio.crowd.playing, "the crowd loop is still on at the post-match screen")
				_check(season.observed_ticks == _view.sim.tick,
						"the season observed %d ticks of a %d-tick match" % [season.observed_ticks, _view.sim.tick])
				_key(KEY_ENTER)  # Continue
				var expected := "hub" if season.ending == Season.Ending.NONE else "ending"
				_check(flow.screen == expected and season.matchday == 1, "Continue led to '%s'" % flow.screen)
				while season.ending == Season.Ending.NONE:  # the rest of the season, headless
					var sim := season.create_player_match()
					season.play_headless(sim, true)
					season.finish_matchday(sim)
				flow.show_current()
				_check(flow.screen == "ending", "a finished season showed '%s'" % flow.screen)
				var old_seed := season.season_seed
				_key(KEY_ENTER)  # New run
				_check(flow.screen == "club_select" and flow.season.season_seed == old_seed + 1, "New run didn't restart")
				return _finish()
	return false


func _finish() -> bool:
	print("season smoke: FAIL" if _failed else "season smoke: OK")
	quit(1 if _failed else 0)
	return true


## Presses and releases `key` (buttons act on release).
func _key(key: Key) -> void:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = key
		e.keycode = key
		e.pressed = down
		root.push_input(e)


func _check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL: " + message)
		_failed = true
