class_name RollingRock2D
extends Node2D
## A loose rock that can be let go to roll down the hill at you.
##
## It lives on the same one-dimensional hill as the boulder, so "did it hit
## you" is a subtraction rather than a collision, for the same reason the
## Stardust caches are.

signal struck

var distance: float = 0.0
var velocity: float = 0.0
var radius: float = 0.42
var released: bool = false
var spent: bool = false

var _slope: Slope = null
var _spin: float = 0.0


static func make(at_distance: float, new_radius: float) -> RollingRock2D:
	var rock := RollingRock2D.new()
	rock.distance = at_distance
	rock.radius = new_radius
	rock.name = "RollingRock"
	return rock


func place(slope: Slope) -> void:
	_slope = slope
	add_to_group("rolling_rock")
	_sync()


## Let it go. Until this is called it sits where it was placed.
func release() -> void:
	if released:
		return
	released = true
	velocity = -0.5


func _physics_process(delta: float) -> void:
	if not released or spent or _slope == null:
		return
	# Rolls downhill under gravity along the slope, with a little drag so it
	# settles at a speed rather than accelerating forever.
	var incline := _slope.incline_at_distance(distance)
	velocity += -9.8 * sin(incline) * delta
	velocity -= velocity * 0.22 * delta
	distance += velocity * delta
	_spin += (velocity * delta) / maxf(radius, 0.01)
	if distance <= 0.0:
		spent = true
		queue_free()
		return
	_sync()


## Kilograms, at the boulder's own density: the same stone, less of it.
func mass() -> float:
	return 900.0 * pow(radius / 1.35, 3.0)


## Has it reached the boulder? If so, hit it.
func check(boulder: Boulder2D) -> void:
	if spent or not released:
		return
	if absf(distance - boulder.distance) > radius + boulder.radius:
		return
	spent = true
	boulder.struck_by(mass(), velocity)
	struck.emit()
	EventBus.hazard_triggered.emit("rolling_rock", position)
	EventBus.camera_shake_requested.emit(0.45)
	_bounce_away()


## Glance off, up and over the boulder, rather than blinking out of existence.
func _bounce_away() -> void:
	remove_from_group("rolling_rock")
	var from := position
	var fly := create_tween()
	fly.tween_method(
		func(t: float) -> void:
			position = from + Vector2(-70.0 * t, -190.0 * t + 260.0 * t * t)
			_spin -= 0.12
			modulate.a = 1.0 - t * t
			queue_redraw(),
		0.0, 1.0, 0.8
	)
	fly.tween_callback(queue_free)


func _sync() -> void:
	if _slope == null:
		return
	position = Slope.to_pixels(
		_slope.point_at_distance(distance)
		+ _slope.normal_at(distance) * radius
	)
	queue_redraw()


## The boulder's own sheet, small and darker: it is the same kind of rock.
func _draw() -> void:
	var frame := wrapi(
		roundi(_spin / TAU * Boulder2D.SHEET_FRAMES), 0, Boulder2D.SHEET_FRAMES
	)
	var tile := Vector2.ONE * Boulder2D.SHEET_TILE
	var half := radius * Slope.PIXELS_PER_METRE * Boulder2D.SPRITE_SPAN
	draw_texture_rect_region(
		Boulder2D.ROLL_SHEET, Rect2(-half, -half, half * 2.0, half * 2.0),
		Rect2(Vector2(
			frame % Boulder2D.SHEET_COLUMNS, frame / Boulder2D.SHEET_COLUMNS
		) * tile, tile),
		SpriteTint.for_colour(
			Color(0.36, 0.33, 0.31), Boulder2D.SHEET_MEAN, Boulder2D.SHEET_PEAK)
	)
