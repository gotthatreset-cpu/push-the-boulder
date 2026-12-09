shader_type canvas_item;
// Darkens the corners of the screen. Driven by the HUD, which raises the
// strength as stamina runs out, so the edges close in as you tire.
//
// This is a 2D canvas shader and always was: it survived the move from three
// dimensions to two untouched, unlike the grass shader next to it, which did
// not survive and did not need to.

uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform float softness : hint_range(0.05, 1.5) = 0.75;
uniform vec4 tint : source_color = vec4(0.0, 0.0, 0.0, 1.0);
// Keeps the vignette circular whatever shape the window is.
uniform float aspect = 1.0;

void fragment() {
	vec2 centred = UV - vec2(0.5);
	centred.x *= aspect;
	float distance = length(centred) * 1.41421356;
	// smoothstep from the inner edge out, so there is no hard ring.
	float amount = smoothstep(1.0 - softness, 1.0, distance) * strength;
	COLOR = vec4(tint.rgb, tint.a * amount);
}
