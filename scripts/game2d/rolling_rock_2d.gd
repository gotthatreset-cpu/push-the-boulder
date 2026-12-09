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


## Has it reached the rock, or the person behind it?
func check(target_distance: float, target_radius: float) -> void:
	if spent or not released:
		return
	if absf(distance - target_distance) > radius + target_radius:
		return
	spent = true
	struck.emit()
	EventBus.hazard_triggered.emit("rolling_rock", position)
	EventBus.camera_shake_requested.emit(0.45)
	queue_free()


func _sync() -> void:
	if _slope == null:
		return
	position = Slope.to_pixels(
		_slope.point_at_distance(distance)
		+ _slope.normal_at(distance) * radius
	)
	queue_redraw()


func _draw() -> void:
	var r := radius * Slope.PIXELS_PER_METRE
	draw_circle(Vector2.ZERO, r, Color(0.38, 0.35, 0.33))
	draw_circle(Vector2(r * 0.2, r * 0.18), r * 0.78, Color(0.29, 0.27, 0.25))
	# One speck, rotated, so the spin is visible.
	draw_circle(Vector2(cos(_spin), sin(_spin)) * r * 0.5, r * 0.2,
		Color(0.48, 0.45, 0.42))
