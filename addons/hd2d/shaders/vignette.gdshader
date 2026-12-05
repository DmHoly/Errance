shader_type canvas_item;
// Vignettage subtil (seul effet de rendu non natif de Godot). Aucune pixelisation : l'image finale reste haute définition.
uniform float intensity : hint_range(0.0, 1.0) = 0.22;
uniform float radius : hint_range(0.2, 1.5) = 0.85;

void fragment() {
	vec2 uv = UV - 0.5;
	uv.x *= 1.15;
	float d = length(uv) / radius;
	float v = smoothstep(0.55, 1.15, d);
	COLOR = vec4(0.0, 0.0, 0.0, v * intensity);
}
