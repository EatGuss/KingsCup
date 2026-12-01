class_name ShoutBar
extends Control
## The strip at the pitch's top-left: your hype bar and three shout buttons ("BLOOD 4"), with the Q/W/E keys hinted
## beneath. It overlays the pitch area on a translucent backing, since the pitch's top-left corner sits under it.
## Reads the sim; its only write is fire_shout() on a click (Q/W/E do the same).

## The hype bar: HYPE_FRAME_PATH's frame art over this rect, the fill inside its empty interior (HYPE_FILL_INSET, from
## the frame's top-left) so it never covers the outline.
const HYPE_RECT: Rect2 = Rect2(2.0, 2.0, 104.0, 16.0)
const HYPE_FRAME_PATH: String = "res://assets/sprites/hype_bar_frame.png"
const HYPE_FILL_INSET: Rect2 = Rect2(4.0, 5.0, 96.0, 6.0)
const BUTTON_LEFT: float = 110.0  # 4 px right of the hype frame
const BUTTON_WIDTH: float = 62.0  # the widest label, "PRECISE 2" (58 px in the pixel font), with 2 px each side
const BUTTON_GAP: float = 3.0
const BUTTON_HEIGHT: float = 16.0
const KEY_HINT_HEIGHT: float = 9.0
const FONT_SIZE: int = 8
const KEYS: Array[String] = ["Q", "W", "E"]  # by slot, matching the shout_1..3 actions
const BACKING: Color = Color(0.0, 0.0, 0.0, 0.6)
const HYPE_EMPTY: Color = Color("3a6ea5")
const HYPE_FULL: Color = Color("8b4fd0")
const BAR_BACK: Color = Color("14171b")
const BUTTON_COLOR: Color = Color("3d5a8a")
const BUTTON_OFF_COLOR: Color = Color("2a2f36")
const TEXT_COLOR: Color = Color("e8e8e8")
const TEXT_OFF_COLOR: Color = Color("6c7078")

var view: MatchView
var balance: BalanceData

var _hype_frame: Texture2D


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_hype_frame = load(HYPE_FRAME_PATH) as Texture2D
	size = Vector2(BUTTON_LEFT + 3.0 * BUTTON_WIDTH + 2.0 * BUTTON_GAP + 2.0, HYPE_RECT.end.y + 2.0 + KEY_HINT_HEIGHT)


func _process(_delta: float) -> void:
	queue_redraw()


## Local rect of the button for shout `slot`.
func shout_rect(slot: int) -> Rect2:
	return Rect2(BUTTON_LEFT + slot * (BUTTON_WIDTH + BUTTON_GAP), HYPE_RECT.position.y, BUTTON_WIDTH, BUTTON_HEIGHT)


func _gui_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT or view.sim == null:
		return
	for slot in MatchSim.SHOUT_SLOTS:
		if shout_rect(slot).has_point(click.position):
			view.sim.fire_shout(view.player_team, slot)  # refused, changing nothing, if not ready or unaffordable
			accept_event()


func _draw() -> void:
	var sim := view.sim
	if sim == null:
		return
	var font := get_theme_default_font()
	draw_rect(Rect2(Vector2.ZERO, size), BACKING)
	# Hype: a gradient from HYPE_EMPTY at the left to the colour of the current level at the fill's edge.
	var hype := sim.hype(view.player_team)
	var level := clampf(float(hype) / maxi(balance.hype_max, 1), 0.0, 1.0)
	var fill := Rect2(HYPE_RECT.position + HYPE_FILL_INSET.position, HYPE_FILL_INSET.size)
	draw_rect(fill, BAR_BACK)
	if level > 0.0:
		var right := fill.position.x + fill.size.x * level
		var edge := HYPE_EMPTY.lerp(HYPE_FULL, level)
		draw_polygon(PackedVector2Array([fill.position, Vector2(right, fill.position.y), Vector2(right, fill.end.y),
				Vector2(fill.position.x, fill.end.y)]), PackedColorArray([HYPE_EMPTY, edge, edge, HYPE_EMPTY]))
	draw_texture(_hype_frame, HYPE_RECT.position)
	var baseline := HYPE_RECT.position.y + (HYPE_RECT.size.y + font.get_ascent(FONT_SIZE) - font.get_descent(FONT_SIZE)) / 2.0
	draw_string(font, Vector2(HYPE_RECT.position.x, baseline), "%d" % hype, HORIZONTAL_ALIGNMENT_CENTER,
			HYPE_RECT.size.x, FONT_SIZE, TEXT_COLOR)
	var list := sim.shouts(view.player_team)
	for slot in mini(list.size(), MatchSim.SHOUT_SLOTS):
		var s := list[slot]
		var r := shout_rect(slot)
		var on := sim.can_fire_shout(view.player_team, slot)
		draw_rect(r, BUTTON_COLOR if on else BUTTON_OFF_COLOR)
		draw_string(font, Vector2(r.position.x, baseline), "%s %d" % [s.short_name, s.hype_cost],
				HORIZONTAL_ALIGNMENT_CENTER, r.size.x, FONT_SIZE, TEXT_COLOR if on else TEXT_OFF_COLOR)
		draw_string(font, Vector2(r.position.x, r.end.y + 1.0 + font.get_ascent(FONT_SIZE)), KEYS[slot],
				HORIZONTAL_ALIGNMENT_CENTER, r.size.x, FONT_SIZE, TEXT_OFF_COLOR)
