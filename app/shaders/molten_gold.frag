#version 460 core
// Molten gold: slow light and dark bands with bright veins that wander
// through them. Drawn inside a number, a kanji, a bar or a line.
precision highp float;

#include <flutter/runtime_effect.glsl>

// Where the thing is and how big.
uniform vec4 box;
// The seconds it has flowed.
uniform float seconds;
// How wide the bands are.
uniform float grain;
// 1 for a bar: it flows to the right, and is brightest at that end.
uniform float along;
// 1 while it burns, 0 once it only glows.
uniform float heat;
uniform vec4 deep;
uniform vec4 gold;
uniform vec4 light;
uniform vec4 glint;

out vec4 color;

float scatter(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

float wave(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
  return mix(
    mix(scatter(i), scatter(i + vec2(1.0, 0.0)), f.x),
    mix(scatter(i + vec2(0.0, 1.0)), scatter(i + vec2(1.0, 1.0)), f.x),
    f.y);
}

float soft(vec2 p) {
  return wave(p) * 0.65 + wave(p * 2.1 + 3.3) * 0.35;
}

void main() {
  vec2 p = FlutterFragCoord().xy - box.xy;
  float x = p.x / grain;
  // From the foot up, or from the right end of a bar.
  float up = mix((box.w - p.y) / box.w, (box.z - p.x) / (grain * 4.0), along);
  vec2 q = mix(
    vec2(x * 0.75, up * 0.52 * box.w / grain - seconds * 0.34),
    vec2(up * 0.7 + seconds * 0.45, p.y / grain * 0.15 + 0.5),
    along);
  vec2 bend = vec2(
    soft(q * 1.1 + vec2(0.0, seconds * 0.12)),
    soft(q * 1.1 + vec2(7.0, -seconds * 0.1))) - 0.5;
  float band = soft(q + bend * 1.5);
  float vein = 1.0 - abs(2.0 * soft(q * 1.15 + bend * 1.9 + 4.0) - 1.0);

  vec3 c = mix(gold.rgb, deep.rgb, mix(smoothstep(0.35, 1.05, up), 0.4, along));
  c = mix(c, light.rgb, smoothstep(0.25, 0.7, band));
  c = mix(c, glint.rgb, pow(vein, 7.0) * (0.45 + 0.5 * heat));
  c = mix(c, glint.rgb, along * smoothstep(0.6, 0.0, up) * 0.8);
  color = vec4(c, 1.0);
}
