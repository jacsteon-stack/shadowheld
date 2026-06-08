## Pooled floating combat text. Node2D so it lives in the world; draws its own
## string in local space and fades over TTL. Reused via spawn() after death.
class_name DamageNumber
extends Node2D

const TTL: float = 0.5
const RISE_SPEED: float = 40.0   # px/s upward
const FONT_SIZE: int = 22

var alive: bool = false
var text: String = ""
var _color: Color = Color.YELLOW
var _life: float = 0.0


func spawn(at: Vector2, value: int, color: Color) -> void:
	position = at
	text = str(value)
	_color = color
	_life = 0.0
	alive = true
	visible = true
	queue_redraw()


func tick(delta: float) -> void:
	if not alive:
		return
	_life += delta
	position.y -= RISE_SPEED * delta
	if _life >= TTL:
		alive = false
		visible = false
	queue_redraw()


func _draw() -> void:
	if not alive:
		return
	var font: Font = ThemeDB.fallback_font
	var alpha: float = clampf(1.0 - _life / TTL, 0.0, 1.0)
	var col := Color(_color.r, _color.g, _color.b, alpha)
	draw_string(font, Vector2(-12, 0), text, HORIZONTAL_ALIGNMENT_CENTER, -1, FONT_SIZE, col)
