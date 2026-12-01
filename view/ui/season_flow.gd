class_name SeasonFlow
extends Control
## The season's screens over the whole viewport: club select, the hub, post-match and the ending. Owns the Season and
## hands MatchView your matches to play. Built from code-created Buttons and Labels, so every screen works from the
## keyboard (arrows and Tab move, Enter or Space presses) as well as the mouse; each screen's main button takes focus,
## and focus is released when a match starts so Space reaches the match's pause.
## Panoptes watches from the top of club select, the hub and the endings, at 1x (cropped on club select, never scaled),
## open, or shut on a sacking or a smiting; it blinks on club select and the hub. Never during a match. The frame is
## narrower than the screen, so the strips beside it are its own outer edges, mirrored, to carry the sky across.

## Panoptes' frames, open to shut.
const EYE_PATHS: Array[String] = [
	"res://assets/sprites/panoptes_eye_0.png", "res://assets/sprites/panoptes_eye_1.png",
	"res://assets/sprites/panoptes_eye_2.png", "res://assets/sprites/panoptes_eye_3.png",
]
const EYE_OPEN: int = 0
const EYE_SHUT: int = 3
## On club select only the frame's bottom EYE_CROP_HEIGHT px (pupils and the central eye) show, the lid band cropped off.
const EYE_CROP_HEIGHT: float = 100.0
## A blink, every BLINK_EVERY_SECONDS of real time: these frames, BLINK_FRAME_SECONDS each.
const BLINK_FRAMES: Array[int] = [0, 1, 2, 3, 2, 1, 0]
const BLINK_EVERY_SECONDS: float = 8.0
const BLINK_FRAME_SECONDS: float = 0.08
## The pixel fonts' native sizes only (the project theme, view/ui/pixel_theme.tres): titles in its Heading variation,
## everything else in the body font.
const TITLE_SIZE: int = 16
const TEXT_SIZE: int = 8
const SMALL_SIZE: int = 8
## On club select, each manager race's shout list wraps at this width so the row fits the screen.
const RACE_SHOUTS_WIDTH: float = 200.0
const MARGIN: int = 10
const BACK_COLOR: Color = Color("14171b")
const HIGHLIGHT: Color = Color(1.0, 0.85, 0.3)
const DIM: Color = Color("9aa0a8")
const KINGDOM: String = "Miravalle"
const GOD: String = "Panoptes, the King in the Sky"
const TABLE_HEADERS: Array[String] = ["#", "Club", "P", "W", "D", "L", "GF", "GA", "GD", "Pts"]
const KEYS_HINT: String = "Space pause   1/2/3 speed   Q/W/E shouts   click a card to substitute   F1 debug   M mute"

var view: MatchView
var balance: BalanceData
var season: Season
## The screen showing: "club_select", "hub", "post_match" or "ending", or "" while a match is on. Read-only.
var screen: String = ""

var _clubs: Array[ClubData] = []
var _races: Array[ManagerData] = []
var _pick_club: int = 0
var _pick_race: int = 0
var _match: MatchSim
## The table and meters before your current match, for the post-match screen.
var _rows_before: Array[Dictionary] = []
var _meters_before: Vector2
var _squad_grid: GridContainer
var _eye_frames: Array[Texture2D] = []
## How this screen shows Panoptes: 0 not at all, 1 the full frame, 2 cropped to EYE_CROP_HEIGHT.
var _eye_mode: int = 0
## The frame when not blinking (EYE_OPEN or EYE_SHUT), and whether this screen blinks.
var _eye_rest: int = EYE_OPEN
var _eye_blinks: bool = false
var _blink_clock: float = 0.0


func _ready() -> void:
	size = get_viewport_rect().size
	_clubs = Season.load_clubs()
	_races = Season.load_races()
	for path in EYE_PATHS:
		_eye_frames.append(load(path) as Texture2D)
	view.match_finished.connect(_on_match_finished)
	view.tick_advanced.connect(func() -> void: season.observe(view.sim))


func _process(delta: float) -> void:
	if visible and _eye_blinks:
		_blink_clock += delta  # real time, so the blink doesn't follow the match speed
		queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BACK_COLOR)
	if _eye_mode == 0:
		return
	var frame := _eye_frames[_eye_frame()]
	var w := float(frame.get_width())
	var h := _eye_height(_eye_mode)  # the frame's bottom h px show: all of it, or the crop
	var src_y := frame.get_height() - h
	var left := (size.x - w) / 2.0
	draw_texture_rect_region(frame, Rect2(left, 0.0, w, h), Rect2(0.0, src_y, w, h))
	# The sky goes on past the frame: its outer `left` px each side, mirrored about the frame's edge so the texture runs
	# on unbroken. A negative width flips the region within the rect; the rect still starts at its x.
	draw_texture_rect_region(frame, Rect2(0.0, 0.0, -left, h), Rect2(0.0, src_y, left, h))
	draw_texture_rect_region(frame, Rect2(left + w, 0.0, -left, h), Rect2(w - left, src_y, left, h))


## The frame showing now: the resting one, or a step of the blink that ends each BLINK_EVERY_SECONDS (so a screen
## opens with the eye open).
func _eye_frame() -> int:
	if not _eye_blinks:
		return _eye_rest
	var blink := BLINK_FRAMES.size() * BLINK_FRAME_SECONDS
	var into := fmod(_blink_clock, BLINK_EVERY_SECONDS) - (BLINK_EVERY_SECONDS - blink)
	return _eye_rest if into < 0.0 else BLINK_FRAMES[mini(int(into / BLINK_FRAME_SECONDS), BLINK_FRAMES.size() - 1)]


## How tall Panoptes stands at the top of a screen in eye mode `mode`.
func _eye_height(mode: int) -> float:
	if mode == 0:
		return 0.0
	return float(_eye_frames[0].get_height()) if mode == 1 else EYE_CROP_HEIGHT


## A new run from `season_seed`: club select.
func start(season_seed: int) -> void:
	season = Season.new(season_seed, balance, _clubs)
	_show_club_select()


## The screen for where the run stands: the ending once it's over, else the hub.
func show_current() -> void:
	if season.ending != Season.Ending.NONE:
		_show_ending()
	else:
		_show_hub()


func _show_club_select() -> void:
	var box := _screen("club_select", 2, EYE_OPEN, true)
	box.add_theme_constant_override("separation", 2)
	_label(box, "King's Cup: the league of %s. Choose your club." % KINGDOM, TITLE_SIZE, HIGHLIGHT)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	box.add_child(row)
	var clubs_col := VBoxContainer.new()
	clubs_col.add_theme_constant_override("separation", 0)
	row.add_child(clubs_col)
	var club_group := ButtonGroup.new()
	var first: Button = null
	for c in _clubs.size():
		var club := _clubs[c]
		var b := _button(clubs_col, "%s   tier %d   %s" % [club.display_name, club.tier, club.species_lean], func() -> void:
			_pick_club = c
			_show_squad(c)
			_race_buttons_focus())
		b.toggle_mode = true
		b.button_group = club_group
		b.button_pressed = c == _pick_club
		b.add_theme_color_override("font_color", club.colour)
		b.focus_entered.connect(_show_squad.bind(c))
		if c == _pick_club:
			first = b
	_squad_grid = GridContainer.new()
	_squad_grid.columns = 4
	_squad_grid.add_theme_constant_override("h_separation", 6)
	_squad_grid.add_theme_constant_override("v_separation", 2)  # 8 px rows of the pixel font would touch
	_squad_grid.custom_minimum_size.x = 190.0
	row.add_child(_squad_grid)
	var race_col := VBoxContainer.new()
	row.add_child(race_col)
	_label(race_col, "Your manager", TEXT_SIZE, DIM)
	var race_group := ButtonGroup.new()
	for r in _races.size():
		var race := _races[r]
		var b := _button(race_col, "%s   (hype x%.1f)" % [race.display_name, race.hype_gain_mult], func() -> void:
			_pick_race = r
			_start_button().grab_focus())
		b.toggle_mode = true
		b.button_group = race_group
		b.button_pressed = r == _pick_race
		b.name = "Race%d" % r
		b.tooltip_text = ", ".join(race.shouts.map(func(s: ShoutData) -> String: return s.display_name))
		var shouts := _label(race_col, b.tooltip_text, SMALL_SIZE, DIM)
		shouts.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART  # the elf's list is wider than the row has room for
		shouts.custom_minimum_size.x = RACE_SHOUTS_WIDTH
	var start := _button(race_col, "Start the season", _on_start)
	start.name = "Start"
	_label(box, "Arrows or Tab to move, Enter to choose.   Season seed %d" % season.season_seed, SMALL_SIZE, DIM)
	_show_squad(_pick_club)
	first.grab_focus()


func _race_buttons_focus() -> void:
	(find_child("Race%d" % _pick_race, true, false) as Button).grab_focus()


func _start_button() -> Button:
	return find_child("Start", true, false) as Button


## Club `c`'s starting XI on the club select screen: number and line, name, species, average attribute. (The bench is on
## the in-match bar; the list is the XI so Panoptes fits above it.)
func _show_squad(c: int) -> void:
	for child in _squad_grid.get_children():
		_squad_grid.remove_child(child)
		child.queue_free()
	var squad: Array = season.squads[c]
	for i in MatchSim.STARTERS:
		var p: SquadGen.Player = squad[i]
		for cell in ["%d %s" % [i + 1, p.line], p.name, p.species.display_name, str(p.rating())]:
			_label(_squad_grid, cell, SMALL_SIZE)


func _on_start() -> void:
	season.choose(_pick_club, _races[_pick_race])
	_show_hub()


func _show_hub() -> void:
	var box := _screen("hub", 1, EYE_OPEN, true)
	var mine := _clubs[season.player_club]
	_label(box, "%s, matchday %d of %d" % [mine.display_name, season.matchday + 1, Season.MATCHDAYS], TITLE_SIZE, HIGHLIGHT)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	box.add_child(row)
	_table(row, season.table(), [])
	var side := VBoxContainer.new()
	row.add_child(side)
	_meter(side, "The Citizens", season.citizens)
	_meter(side, "The Eye (%s)" % GOD, season.eye)
	var f := season.player_fixture()
	_label(side, "Next: %s v %s" % [_clubs[f.x].display_name, _clubs[f.y].display_name])
	_label(side, "You manage the %s side as the %s." % ["home" if season.player_team() == 0 else "away",
		season.player_manager.display_name], SMALL_SIZE, DIM)
	_button(side, "Play matchday %d" % (season.matchday + 1), _on_play).grab_focus()
	_label(side, "Season seed %d" % season.season_seed, SMALL_SIZE, DIM)
	_label(box, KEYS_HINT, SMALL_SIZE, DIM)


func _on_play() -> void:
	_rows_before = season.table()
	_meters_before = Vector2(season.citizens, season.eye)
	_match = season.create_player_match()
	var f := season.player_fixture()
	screen = ""
	get_viewport().gui_release_focus()  # Space must reach the match's pause, not a hidden button
	hide()
	view.play_match(_match, season.player_team(), PackedStringArray([_clubs[f.x].display_name,
		_clubs[f.y].display_name]), season.player_names(f.x, f.y))


func _on_match_finished() -> void:
	var day := season.matchday
	var mine := season.player_fixture_index()
	season.finish_matchday(_match)
	var box := _screen("post_match")
	var f: Vector2i = season.fixtures[day][mine]
	var team := 0 if f.x == season.player_club else 1
	var outcome := "Draw"
	if _match.score[team] != _match.score[1 - team]:
		outcome = "Win" if _match.score[team] > _match.score[1 - team] else "Loss"
	_label(box, "Full time: %s %d - %d %s   (%s)" % [_clubs[f.x].display_name, _match.score[0], _match.score[1],
		_clubs[f.y].display_name, outcome], TITLE_SIZE, HIGHLIGHT)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	box.add_child(row)
	_table(row, season.table(), _rows_before)
	var side := VBoxContainer.new()
	row.add_child(side)
	_label(side, "Elsewhere on matchday %d" % (day + 1), TEXT_SIZE, DIM)
	for i in season.fixtures[day].size():
		if i != mine:
			var o: Vector2i = season.fixtures[day][i]
			var r: Vector2i = season.results[day][i]
			_label(side, "%s %d - %d %s" % [_clubs[o.x].display_name, r.x, r.y, _clubs[o.y].display_name], SMALL_SIZE)
	_label(side, "The Citizens  %.0f -> %.0f  (%+.1f)" % [_meters_before.x, season.citizens,
		season.citizens - _meters_before.x])
	_label(side, "The Eye  %.1f -> %.1f  (%+.1f)" % [_meters_before.y, season.eye, season.eye - _meters_before.y])
	_button(side, "Continue", show_current).grab_focus()


func _show_ending() -> void:
	var shut := season.ending in [Season.Ending.SACKED, Season.Ending.SMITTEN]  # the god turns away
	var box := _screen("ending", 1, EYE_SHUT if shut else EYE_OPEN, false)
	var rows := season.table()
	var place := Season.position_in(rows, season.player_club)
	var name := _clubs[season.player_club].display_name
	var title := ""
	match season.ending:
		Season.Ending.CHAMPION:
			title = "Champions of %s! %s lift the King's Cup." % [KINGDOM, name]
		Season.Ending.MID_TABLE:
			title = "Season over: %s finish %s of %d." % [name, _ordinal(place), _clubs.size()]
		Season.Ending.SACKED:
			title = "Sacked after matchday %d. The Citizens have had enough of you." % season.matchday
		Season.Ending.SMITTEN:
			title = "Smitten by %s after matchday %d." % [GOD, season.matchday]
	_label(box, title, TITLE_SIZE, HIGHLIGHT)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	box.add_child(row)
	_table(row, rows, [])
	var side := VBoxContainer.new()
	row.add_child(side)
	_meter(side, "The Citizens", season.citizens)
	_meter(side, "The Eye", season.eye)
	_button(side, "New run", func() -> void: start(season.season_seed + 1)).grab_focus()


## Clears the flow and shows it as screen `id`, with Panoptes on top in `eye_mode` (0 none, 1 full, 2 cropped) resting
## on frame `eye_rest` and blinking if `blinks`; returns the box to fill, below the eye.
func _screen(id: String, eye_mode: int = 0, eye_rest: int = EYE_OPEN, blinks: bool = false) -> VBoxContainer:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	screen = id
	_eye_mode = eye_mode
	_eye_rest = eye_rest
	_eye_blinks = blinks
	show()
	queue_redraw()
	var margin := MarginContainer.new()
	margin.size = size
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, MARGIN)
	margin.add_theme_constant_override("margin_top", MARGIN + roundi(_eye_height(eye_mode)))
	add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)
	return box


## The league table into `parent`; with `before` (an earlier table()), a column of places moved (+ up, - down).
func _table(parent: Control, rows: Array[Dictionary], before: Array[Dictionary]) -> void:
	var grid := GridContainer.new()
	grid.columns = TABLE_HEADERS.size() + (1 if not before.is_empty() else 0)
	grid.add_theme_constant_override("h_separation", 8)
	parent.add_child(grid)
	var headers := TABLE_HEADERS.duplicate()
	if not before.is_empty():
		headers.append("Move")
	for h: String in headers:
		_label(grid, h, SMALL_SIZE, DIM)
	for i in rows.size():
		var r: Dictionary = rows[i]
		var color := HIGHLIGHT if r["club"] == season.player_club else Color.WHITE
		var cells := [str(i + 1), _clubs[r["club"]].display_name, r["played"], r["won"], r["drawn"], r["lost"], r["gf"],
			r["ga"], "%+d" % r["gd"], r["points"]]
		if not before.is_empty():
			var moved := Season.position_in(before, r["club"]) - (i + 1)
			cells.append("%+d" % moved if moved != 0 else "-")
		for cell in cells:
			_label(grid, str(cell), SMALL_SIZE, color)


func _meter(parent: Control, title: String, value: float) -> void:
	_label(parent, "%s  %.0f" % [title, value])
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(160.0, 6.0)
	bar.show_percentage = false
	bar.value = value
	for part: String in ["background", "fill"]:
		var style := StyleBoxFlat.new()
		style.bg_color = HIGHLIGHT if part == "fill" else Color("2a3038")
		bar.add_theme_stylebox_override(part, style)
	parent.add_child(bar)


func _label(parent: Control, text: String, font_size: int = TEXT_SIZE, color: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	if font_size == TITLE_SIZE:
		l.theme_type_variation = &"Heading"
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


func _button(parent: Control, text: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.pressed.connect(on_press)
	parent.add_child(b)
	return b


func _ordinal(n: int) -> String:
	var suffix := "th"
	if n % 100 < 11 or n % 100 > 13:
		suffix = ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10]
	return "%d%s" % [n, suffix]
