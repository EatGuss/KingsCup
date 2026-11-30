class_name PlayerPanel
extends Control
## The bar along the bottom: a card per formation slot of your side, view.player_team (number, role, favour bar, name,
## Grace, Wretch marker and part, yellow card, sent off, queued substitution). Clicking a card opens the bench as a row of cards just above the bar;
## clicking a bench player queues the swap; Esc or the card being replaced closes it; clicking a queued card cancels
## it. Reads the sim; its only writes go through queue_substitution() and cancel_substitution() (shouts are ShoutBar's).
## MatchView creates it under the HUD layer, 96 px tall: the bar is the bottom half, the bench row the top half. Clicks
## arrive in _gui_input() in this control's coordinates; with the bench closed, clicks above the bar pass through.

const CARDS: int = 11
const CARD_SIZE: Vector2 = Vector2(56.0, 44.0)
const GUTTER: float = 2.0
## The bar's top, in local coordinates; the bench row sits above it.
const BAR_TOP: float = 48.0
const PAD: float = 3.0
const FONT_SIZE: int = 8  # the theme font's native size, like SMALL_FONT_SIZE
const SMALL_FONT_SIZE: int = 8
const BAR_WIDTH: float = 36.0
const BAR_HEIGHT: float = 5.0
## A favour bar shows red below this: the warning band above the Wretch threshold (the W marker shows a Wretch).
const FAVOUR_WARNING: float = 25.0
const WRETCH_LETTERS: Array[String] = ["", "H", "T", "A", "L"]  # by PlayerState.WretchPart
const PANEL_COLOR: Color = Color("1b1f24")
const CARD_COLOR: Color = Color("2a3038")
const CARD_OFF_COLOR: Color = Color("202328")
const TEXT_COLOR: Color = Color("e8e8e8")
const TEXT_OFF_COLOR: Color = Color("6c7078")
const BAR_BACK_COLOR: Color = Color("14171b")
const BAR_RED: Color = Color("d9443d")
const BAR_GREY: Color = Color("9aa0a8")
const BAR_GOLD: Color = Color("f2c53d")
const GRACE_COLOR: Color = Color(1.0, 0.85, 0.3)
const WRETCH_COLOR: Color = Color(0.75, 0.3, 1.0)

var view: MatchView
var balance: BalanceData

## Your player whose replacement is being picked (the bench row is open), or -1.
var _choosing: int = -1
## The sim the panel last drew; a new match closes the bench.
var _sim_seen: MatchSim
var _wretch_marker: Texture2D
var _yellow_card: Texture2D


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS  # clicks it doesn't accept (above the closed bar) go on through
	_wretch_marker = load("res://assets/sprites/wretch_marker.png") as Texture2D
	_yellow_card = load("res://assets/sprites/card_yellow.png") as Texture2D


func _process(_delta: float) -> void:
	if view.sim != _sim_seen:
		_sim_seen = view.sim
		_choosing = -1
	queue_redraw()


## Local rect of the bar's card `i` (slot i, 0 at the left).
func card_rect(i: int) -> Rect2:
	return Rect2(Vector2(GUTTER + i * (CARD_SIZE.x + GUTTER), BAR_TOP + GUTTER), CARD_SIZE)


## Local rect of card `k` in the open bench row: 0 is the player being replaced, 1-7 the bench.
func bench_rect(k: int) -> Rect2:
	return Rect2(Vector2(GUTTER + k * (CARD_SIZE.x + GUTTER), GUTTER), CARD_SIZE)


## Your player on card `i` (slot i): whoever holds that slot on the pitch, else the player sent off from it.
func card_player(i: int) -> PlayerState:
	var off: PlayerState = null
	for p in view.sim.players:
		if p.team == view.player_team and p.slot == i:
			if p.on_pitch:
				return p
			off = p
	return off


## Your bench as the open bench row shows it, in squad order: everyone off the pitch who wasn't sent off.
func bench_players() -> Array[PlayerState]:
	var list: Array[PlayerState] = []
	for p in view.sim.players:
		if p.team == view.player_team and not p.on_pitch and not p.is_sent_off:
			list.append(p)
	return list


## True while the bench row is open.
func is_choosing() -> bool:
	return _choosing >= 0


func _gui_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT or view.sim == null:
		return
	var sim := view.sim
	var pos := click.position
	if _choosing >= 0:
		accept_event()
		var bench := bench_players()
		for k in bench.size() + 1:
			if bench_rect(k).has_point(pos):
				if k > 0:
					sim.queue_substitution(view.player_team, _choosing, bench[k - 1].id)  # refused if not allowed
				_choosing = -1  # a pick, or the player being replaced: the row closes
				return
		if pos.y >= BAR_TOP:
			_choosing = -1  # a click on the bar closes it too
		return
	for i in CARDS:
		if card_rect(i).has_point(pos):
			accept_event()
			var p := card_player(i)
			if p != null and p.on_pitch and not sim.cancel_substitution(view.player_team, p.id):  # a queued card cancels
				_choosing = p.id
			return
	if pos.y >= BAR_TOP:
		accept_event()  # the bar's gutters are still the bar


func _unhandled_input(event: InputEvent) -> void:
	if _choosing >= 0 and event.is_action_pressed("ui_cancel"):
		_choosing = -1
		get_viewport().set_input_as_handled()


func _draw() -> void:
	var sim := view.sim
	if sim == null:
		return
	draw_rect(Rect2(0.0, BAR_TOP, size.x, size.y - BAR_TOP), PANEL_COLOR)
	var queued := {}  # out id -> in id
	var queued_in := {}
	for q: Dictionary in sim.queued_substitutions(view.player_team):
		queued[q["out"]] = q["in"]
		queued_in[q["in"]] = true
	for i in CARDS:
		var p := card_player(i)
		var note := ""
		if p.is_sent_off:
			note = "OFF"
		elif queued.has(p.id):
			note = "->%d" % _shirt(sim.players[queued[p.id]])
		_draw_card(card_rect(i), p, p.is_sent_off, note)
	if _choosing >= 0:
		var bench := bench_players()
		draw_rect(Rect2(0.0, 0.0, bench_rect(bench.size()).end.x + GUTTER, BAR_TOP), PANEL_COLOR)
		_draw_card(bench_rect(0), sim.players[_choosing], false, "for")
		draw_rect(bench_rect(0), GRACE_COLOR, false)
		for k in bench.size():
			var p := bench[k]
			var note := "out" if p.is_subbed_off else ("in" if queued_in.has(p.id) else "")
			_draw_card(bench_rect(k + 1), p, note != "", note)


## A card for `p`: greyed if `off`, with `note` (sent off, queued, ...) in place of the Grace and Wretch markers.
## Row 1 shirt, role and markers; row 2 the favour bar; row 3 the name.
func _draw_card(r: Rect2, p: PlayerState, off: bool, note: String) -> void:
	var font := get_theme_default_font()
	draw_rect(r, CARD_OFF_COLOR if off else CARD_COLOR)
	var text := TEXT_OFF_COLOR if off else TEXT_COLOR
	var baseline := r.position.y + 1.0 + font.get_ascent(FONT_SIZE)
	draw_string(font, Vector2(r.position.x + PAD, baseline), "%d %s" % [_shirt(p), _role_letter(p)],
			HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, text)
	var right := r.end.x - PAD
	if note != "":
		draw_string(font, Vector2(right - 30.0, baseline), note, HORIZONTAL_ALIGNMENT_RIGHT, 30.0, SMALL_FONT_SIZE,
				text if off else GRACE_COLOR)
	else:
		var left := right  # markers go right to left: Wretch (marker and part letter) or Grace, then a yellow card
		if p.is_wretch:
			var letter := WRETCH_LETTERS[p.wretch_part]
			left -= font.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, SMALL_FONT_SIZE).x
			draw_string(font, Vector2(left, baseline), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, SMALL_FONT_SIZE, WRETCH_COLOR)
			left -= _wretch_marker.get_width() + 1.0
			draw_texture(_wretch_marker, Vector2(left, r.position.y + 1.0))
		elif p.is_graced:  # the Eye watching him
			var eye := Vector2(right - 4.0, r.position.y + 6.0)
			draw_arc(eye, 3.5, 0.0, TAU, 12, GRACE_COLOR)
			draw_circle(eye, 1.5, GRACE_COLOR)
			left -= 9.0
		if p.yellow_cards > 0:  # booked
			draw_texture(_yellow_card, Vector2(left - _yellow_card.get_width() - 2.0, r.position.y + 2.0))
	var bar := Rect2(r.position.x + PAD, r.position.y + 16.0, BAR_WIDTH, BAR_HEIGHT)
	draw_rect(bar, BAR_BACK_COLOR)
	var fill := bar
	fill.size.x = BAR_WIDTH * clampf(p.favour / 100.0, 0.0, 1.0)
	draw_rect(fill, TEXT_OFF_COLOR if off else _favour_color(p.favour))
	draw_string(font, Vector2(bar.end.x + 2.0, bar.end.y + 1.0), "%d" % roundi(p.favour), HORIZONTAL_ALIGNMENT_LEFT, -1,
			SMALL_FONT_SIZE, text)
	if p.id < view.player_names.size():
		draw_string(font, Vector2(r.position.x + PAD, r.end.y - 6.0), _fit(view.player_names[p.id], r.size.x - 2.0 * PAD),
				HORIZONTAL_ALIGNMENT_LEFT, -1, SMALL_FONT_SIZE, text)


## `text` cut down to fit `width` pixels at SMALL_FONT_SIZE.
func _fit(text: String, width: float) -> String:
	var font := get_theme_default_font()
	while text.length() > 1 and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, SMALL_FONT_SIZE).x > width:
		text = text.left(-1)
	return text


func _favour_color(favour: float) -> Color:
	if favour < FAVOUR_WARNING:
		return BAR_RED
	if favour > PlayerState.FAVOUR_NEUTRAL:  # eligible for a pupil
		return BAR_GOLD
	return BAR_GREY


## His squad number, 1-18 (1-11 the starters).
func _shirt(p: PlayerState) -> int:
	return p.id % MatchSim.SQUAD_SIZE + 1


## G, D, M or F: the line of the slot he plays in (a bench player's natural one).
func _role_letter(p: PlayerState) -> String:
	if p.is_keeper:
		return "G"
	if p.is_back_line:
		return "D"
	if p.is_midfield:
		return "M"
	return "F"
