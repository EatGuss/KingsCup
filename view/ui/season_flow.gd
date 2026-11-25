class_name SeasonFlow
extends Control
## The season's screens over the whole viewport: club select, the hub, post-match and the ending. Owns the Season and
## hands MatchView your matches to play. Built from code-created Buttons and Labels, so every screen works from the
## keyboard (arrows and Tab move, Enter or Space presses) as well as the mouse; each screen's main button takes focus,
## and focus is released when a match starts so Space reaches the match's pause.

const TITLE_SIZE: int = 14
const TEXT_SIZE: int = 10
const SMALL_SIZE: int = 9
const MARGIN: int = 10
const BACK_COLOR: Color = Color("14171b")
const HIGHLIGHT: Color = Color(1.0, 0.85, 0.3)
const DIM: Color = Color("9aa0a8")
const KINGDOM: String = "Miravalle"
const GOD: String = "Panoptes, the King in the Sky"
const TABLE_HEADERS: Array[String] = ["#", "Club", "P", "W", "D", "L", "GF", "GA", "GD", "Pts"]
const KEYS_HINT: String = "Space pause   1/2/3 speed   Q/W/E shouts   click a card to substitute   F1 debug"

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
var _squad_label: Label


func _ready() -> void:
	size = get_viewport_rect().size
	theme = Theme.new()
	theme.default_font_size = TEXT_SIZE
	_clubs = Season.load_clubs()
	_races = Season.load_races()
	view.match_finished.connect(_on_match_finished)
	view.tick_advanced.connect(func() -> void: season.observe(view.sim))


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BACK_COLOR)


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
	var box := _screen("club_select")
	_label(box, "King's Cup: the league of %s" % KINGDOM, TITLE_SIZE, HIGHLIGHT)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	box.add_child(row)
	var clubs_col := VBoxContainer.new()
	row.add_child(clubs_col)
	_label(clubs_col, "Choose your club", TEXT_SIZE, DIM)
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
	var squad_col := VBoxContainer.new()
	squad_col.custom_minimum_size.x = 150.0
	row.add_child(squad_col)
	_squad_label = _label(squad_col, "", SMALL_SIZE)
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
		_label(race_col, "  " + b.tooltip_text, SMALL_SIZE, DIM)
	var start := _button(race_col, "Start the season", _on_start)
	start.name = "Start"
	_label(box, "Arrows or Tab to move, Enter to choose.   Season seed %d" % season.season_seed, SMALL_SIZE, DIM)
	_show_squad(_pick_club)
	first.grab_focus()


func _race_buttons_focus() -> void:
	(find_child("Race%d" % _pick_race, true, false) as Button).grab_focus()


func _start_button() -> Button:
	return find_child("Start", true, false) as Button


## Club `c`'s squad on the club select screen.
func _show_squad(c: int) -> void:
	var club := _clubs[c]
	var rating := PlayerState.ATTR_AVERAGE + season.tier_shift(c)
	var lines: PackedStringArray = ["%s squad (every attribute %d)" % [club.display_name, rating]]
	for i in MatchSim.SQUAD_SIZE:
		lines.append("%2d  %s%s" % [i + 1, _line_letter(i), "" if i < MatchSim.STARTERS else "   bench"])
	_squad_label.text = "\n".join(lines)


func _on_start() -> void:
	season.choose(_pick_club, _races[_pick_race])
	_show_hub()


func _show_hub() -> void:
	var box := _screen("hub")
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
		_clubs[f.y].display_name]))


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
	var box := _screen("ending")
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
			var who := "The Citizens have" if season.citizens <= balance.sack_threshold else "The Eye has"
			title = "Sacked after matchday %d. %s had enough of you." % [season.matchday, who]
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


## Clears the flow and shows it as screen `id`; returns the box to fill.
func _screen(id: String) -> VBoxContainer:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	screen = id
	show()
	var margin := MarginContainer.new()
	margin.size = size
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, MARGIN)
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


## G, D, M or F for squad index `i`: the starters' formation slots, then the bench's.
func _line_letter(i: int) -> String:
	var s := i if i < MatchSim.STARTERS else MatchSim.BENCH_ROLE_SLOTS[i - MatchSim.STARTERS]
	if s == 0:
		return "G"
	if s in MatchSim.BACK_LINE_SLOTS:
		return "D"
	if s in MatchSim.MIDFIELD_SLOTS:
		return "M"
	return "F"


func _ordinal(n: int) -> String:
	var suffix := "th"
	if n % 100 < 11 or n % 100 > 13:
		suffix = ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10]
	return "%d%s" % [n, suffix]
