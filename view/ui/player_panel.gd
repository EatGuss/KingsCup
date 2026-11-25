class_name PlayerPanel
extends Control
## The column right of the pitch: a card per formation slot of your side, view.player_team (number, role, favour bar,
## Grace, Wretch, sent off,
## queued substitution), then hype and the three shout buttons. Clicking a card opens the bench over the cards; clicking
## a bench player queues the swap; Esc or the card being replaced closes it; clicking a queued card cancels it.
## Reads the sim; its only writes go through fire_shout(), queue_substitution() and cancel_substitution().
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

## The home player whose replacement is being picked (the bench is open over the cards), or -1.
var _choosing: int = -1
## The sim the panel last drew; R replaces it, which closes the bench.
var _sim_seen: MatchSim


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


func _process(_delta: float) -> void:
	if view.sim != _sim_seen:
		_sim_seen = view.sim
		_choosing = -1
	queue_redraw()


## Local rect of card `i` (0 at the top). With the bench open, row 0 is the player being replaced and rows 1-7 the bench.
func card_rect(i: int) -> Rect2:
	return Rect2(0.0, i * CARD_HEIGHT, size.x, CARD_HEIGHT - 1.0)


## Your player on card `i` (slot i): whoever holds that slot on the pitch, else the player sent off from it.
func card_player(i: int) -> PlayerState:
	var off: PlayerState = null
	for p in view.sim.players:
		if p.team == view.player_team and p.slot == i:
			if p.on_pitch:
				return p
			off = p
	return off


## Your bench as the open bench shows it, in squad order: everyone off the pitch who wasn't sent off.
func bench_players() -> Array[PlayerState]:
	var list: Array[PlayerState] = []
	for p in view.sim.players:
		if p.team == view.player_team and not p.on_pitch and not p.is_sent_off:
			list.append(p)
	return list


## True while the bench is open over the cards.
func is_choosing() -> bool:
	return _choosing >= 0


## Local rect of the button for shout `slot`.
func shout_rect(slot: int) -> Rect2:
	var top := CARDS * CARD_HEIGHT + GAP + HYPE_ROW_HEIGHT + GAP
	return Rect2(GAP, top + slot * (BUTTON_HEIGHT + GAP), size.x - 2.0 * GAP, BUTTON_HEIGHT)


func _gui_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT or view.sim == null:
		return
	accept_event()
	var sim := view.sim
	for slot in MatchSim.SHOUT_SLOTS:
		if shout_rect(slot).has_point(click.position):
			sim.fire_shout(view.player_team, slot)  # refused, changing nothing, if not ready or unaffordable
			return
	var row := int(click.position.y / CARD_HEIGHT)
	if _choosing >= 0:
		var bench := bench_players()
		if row >= 1 and row <= bench.size():
			sim.queue_substitution(view.player_team, _choosing, bench[row - 1].id)  # refused, changing nothing, if not allowed
		if row <= bench.size():
			_choosing = -1  # a pick, or the player being replaced (row 0): the bench closes
		return
	if row >= CARDS:
		return
	var p := card_player(row)
	if p == null or not p.on_pitch:
		return
	if not sim.cancel_substitution(view.player_team, p.id):  # clicking a queued player takes him off the queue
		_choosing = p.id


func _unhandled_input(event: InputEvent) -> void:
	if _choosing >= 0 and event.is_action_pressed("ui_cancel"):
		_choosing = -1
		get_viewport().set_input_as_handled()


func _draw() -> void:
	var sim := view.sim
	if sim == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), PANEL_COLOR)
	var queued := {}  # out id -> in id
	var queued_in := {}
	for q: Dictionary in sim.queued_substitutions(view.player_team):
		queued[q["out"]] = q["in"]
		queued_in[q["in"]] = true
	if _choosing >= 0:
		var r := card_rect(0)
		_draw_card(r, sim.players[_choosing], false, "for")
		draw_rect(r, GRACE_COLOR, false)
		var bench := bench_players()
		for i in bench.size():
			var p := bench[i]
			var note := "out" if p.is_subbed_off else ("queued" if queued_in.has(p.id) else "")
			_draw_card(card_rect(i + 1), p, note != "", note)
	else:
		for i in CARDS:
			var p := card_player(i)
			var note := ""
			if p.is_sent_off:
				note = "OFF"
			elif queued.has(p.id):
				note = "-> %d" % _shirt(sim.players[queued[p.id]])
			_draw_card(card_rect(i), p, p.is_sent_off, note)
	_draw_shouts(sim)


## A card for `p`: greyed if `off`, with `note` (sent off, queued, ...) in place of the Grace and Wretch markers.
func _draw_card(r: Rect2, p: PlayerState, off: bool, note: String) -> void:
	var font := ThemeDB.fallback_font
	draw_rect(r, CARD_OFF_COLOR if off else CARD_COLOR)
	var text := TEXT_OFF_COLOR if off else TEXT_COLOR
	var baseline := r.position.y + 2.0 + font.get_ascent(FONT_SIZE)
	var label := "%d %s" % [_shirt(p), _role_letter(p)]
	if p.id < view.player_names.size():
		label += "  " + view.player_names[p.id]
	draw_string(font, Vector2(r.position.x + PAD, baseline), label, HORIZONTAL_ALIGNMENT_LEFT, 100.0, FONT_SIZE, text)
	var right := r.end.x - PAD
	if note != "":
		draw_string(font, Vector2(right - 50.0, baseline), note, HORIZONTAL_ALIGNMENT_RIGHT, 50.0, FONT_SIZE,
				text if off else GRACE_COLOR)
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
	draw_string(font, Vector2(PAD, top + font.get_ascent(FONT_SIZE)), "hype %d" % sim.hype(view.player_team), HORIZONTAL_ALIGNMENT_LEFT, -1,
			FONT_SIZE, TEXT_COLOR)
	var bar := Rect2(56.0, top + 3.0, size.x - 56.0 - PAD, BAR_HEIGHT)
	draw_rect(bar, BAR_BACK_COLOR)
	var fill := bar
	fill.size.x = bar.size.x * clampf(float(sim.hype(view.player_team)) / maxi(balance.hype_max, 1), 0.0, 1.0)
	draw_rect(fill, BAR_GOLD)
	var list := sim.shouts(view.player_team)
	for slot in mini(list.size(), MatchSim.SHOUT_SLOTS):
		var s := list[slot]
		var r := shout_rect(slot)
		var on := sim.can_fire_shout(view.player_team, slot)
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
