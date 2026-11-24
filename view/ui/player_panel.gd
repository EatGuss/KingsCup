class_name PlayerPanel
extends Control
## The column right of the pitch: a card per home player (number, role, favour bar, Grace, Wretch, sent off), then
## hype and the three shout buttons. Reads the sim; its only write is fire_shout() on a click (Q/W/E do the same).
## MatchView creates it under the HUD layer; clicks arrive in _gui_input() already in this control's coordinates.

const CARDS: int = 11
const CARD_HEIGHT: float = 26.0
const PAD: float = 4.0
const FONT_SIZE: int = 10
const SMALL_FONT_SIZE: int = 9
const BAR_WIDTH: float = 120.0
const BAR_HEIGHT: float = 6.0
const HYPE_ROW_HEIGHT: float = 12.0
const BUTTON_HEIGHT: float = 18.0
const GAP: float = 2.0
## A favour bar shows red below this: the warning band above the Wretch threshold (the W marker shows a Wretch).
const FAVOUR_WARNING: float = 25.0
const SHOUT_KEYS: Array[String] = ["Q", "W", "E"]  # by slot, matching the shout_1..3 actions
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
const BUTTON_COLOR: Color = Color("3d5a8a")
const BUTTON_OFF_COLOR: Color = Color("2a2f36")

var view: MatchView
var balance: BalanceData


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


func _process(_delta: float) -> void:
	queue_redraw()


## Local rect of card `i` (0 at the top).
func card_rect(i: int) -> Rect2:
	return Rect2(0.0, i * CARD_HEIGHT, size.x, CARD_HEIGHT - 1.0)


## Local rect of the button for shout `slot`.
func shout_rect(slot: int) -> Rect2:
	var top := CARDS * CARD_HEIGHT + GAP + HYPE_ROW_HEIGHT + GAP
	return Rect2(GAP, top + slot * (BUTTON_HEIGHT + GAP), size.x - 2.0 * GAP, BUTTON_HEIGHT)


func _gui_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	for slot in MatchSim.SHOUT_SLOTS:
		if shout_rect(slot).has_point(click.position):
			view.sim.fire_shout(0, slot)  # refused, changing nothing, if not ready or unaffordable
	accept_event()


func _draw() -> void:
	var sim := view.sim
	draw_rect(Rect2(Vector2.ZERO, size), PANEL_COLOR)
	for i in CARDS:
		_draw_card(card_rect(i), sim.players[i])  # home starters are ids 0-10
	_draw_shouts(sim)


func _draw_card(r: Rect2, p: PlayerState) -> void:
	var font := ThemeDB.fallback_font
	var off := not p.on_pitch  # sent off
	draw_rect(r, CARD_OFF_COLOR if off else CARD_COLOR)
	var text := TEXT_OFF_COLOR if off else TEXT_COLOR
	var baseline := r.position.y + 2.0 + font.get_ascent(FONT_SIZE)
	draw_string(font, Vector2(r.position.x + PAD, baseline), "%d %s" % [p.id % MatchSim.SQUAD_SIZE + 1, _role_letter(p)],
			HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, text)
	var right := r.end.x - PAD
	if off:
		draw_string(font, Vector2(right - 30.0, baseline), "OFF", HORIZONTAL_ALIGNMENT_RIGHT, 30.0, FONT_SIZE, text)
	elif p.is_wretch:
		draw_string(font, Vector2(right - 30.0, baseline), "W" + WRETCH_LETTERS[p.wretch_part], HORIZONTAL_ALIGNMENT_RIGHT,
				30.0, FONT_SIZE, WRETCH_COLOR)
	elif p.is_graced:  # the Eye watching him
		var eye := Vector2(right - 4.0, r.position.y + 7.0)
		draw_arc(eye, 3.5, 0.0, TAU, 12, GRACE_COLOR)
		draw_circle(eye, 1.5, GRACE_COLOR)
	var bar := Rect2(r.position.x + PAD, r.position.y + 15.0, BAR_WIDTH, BAR_HEIGHT)
	draw_rect(bar, BAR_BACK_COLOR)
	var fill := bar
	fill.size.x = BAR_WIDTH * clampf(p.favour / 100.0, 0.0, 1.0)
	draw_rect(fill, TEXT_OFF_COLOR if off else _favour_color(p.favour))
	draw_string(font, Vector2(bar.end.x + PAD, bar.end.y + 1.0), "%d" % roundi(p.favour), HORIZONTAL_ALIGNMENT_LEFT, -1,
			SMALL_FONT_SIZE, text)


func _draw_shouts(sim: MatchSim) -> void:
	var font := ThemeDB.fallback_font
	var top := CARDS * CARD_HEIGHT + GAP
	draw_string(font, Vector2(PAD, top + font.get_ascent(FONT_SIZE)), "hype %d" % sim.hype(0), HORIZONTAL_ALIGNMENT_LEFT, -1,
			FONT_SIZE, TEXT_COLOR)
	var bar := Rect2(56.0, top + 3.0, size.x - 56.0 - PAD, BAR_HEIGHT)
	draw_rect(bar, BAR_BACK_COLOR)
	var fill := bar
	fill.size.x = bar.size.x * clampf(float(sim.hype(0)) / maxi(balance.hype_max, 1), 0.0, 1.0)
	draw_rect(fill, BAR_GOLD)
	var list := sim.shouts(0)
	for slot in mini(list.size(), MatchSim.SHOUT_SLOTS):
		var s := list[slot]
		var r := shout_rect(slot)
		var on := sim.can_fire_shout(0, slot)
		draw_rect(r, BUTTON_COLOR if on else BUTTON_OFF_COLOR)
		var text := TEXT_COLOR if on else TEXT_OFF_COLOR
		var baseline := r.position.y + (r.size.y + font.get_ascent(FONT_SIZE) - font.get_descent(FONT_SIZE)) / 2.0
		draw_string(font, Vector2(r.position.x + PAD, baseline), "%s  %s" % [SHOUT_KEYS[slot], s.display_name],
				HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, text)
		draw_string(font, Vector2(r.end.x - PAD - 20.0, baseline), "%d" % s.hype_cost, HORIZONTAL_ALIGNMENT_RIGHT, 20.0,
				FONT_SIZE, text)


func _favour_color(favour: float) -> Color:
	if favour < FAVOUR_WARNING:
		return BAR_RED
	if favour > PlayerState.FAVOUR_NEUTRAL:  # eligible for a pupil
		return BAR_GOLD
	return BAR_GREY


## G, D, M or F: the line of the slot he plays in.
func _role_letter(p: PlayerState) -> String:
	if p.is_keeper:
		return "G"
	if p.is_back_line:
		return "D"
	if p.is_midfield:
		return "M"
	return "F"
