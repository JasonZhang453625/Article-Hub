// A dom-snapshot-style optical layer for Flutter's Canvas renderer.
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec2 uOrigin;
uniform vec2 uAxisX;
uniform vec2 uAxisY;
uniform vec2 uSceneSize;
uniform float uBend;
uniform vec3 uBase;
uniform sampler2D uBackdrop;
out vec4 fragColor;

vec3 scene(vec2 p) {
  vec2 uv = (uOrigin + p.x * uAxisX + p.y * uAxisY) / uSceneSize;
  vec4 color = texture(uBackdrop, clamp(uv, 0.0, 1.0));
  return color.rgb + uBase * (1.0 - color.a);
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  vec2 halfSize = uSize * 0.5;
  float radius = min(halfSize.x, halfSize.y);
  vec2 axis = halfSize - radius;
  vec2 d = p - halfSize;
  vec2 normal = d - clamp(d, -axis, axis);
  float magnitude = length(normal);
  normal /= max(magnitude, 0.001);
  float depth = radius - magnitude;
  float profile = pow(clamp(1.0 - depth / (radius * 0.82), 0.0, 1.0), 1.55);
  vec2 inward = -normal * (uBend * profile);
  vec2 projected = halfSize + d * 0.94 + inward;
  vec2 dispersion = normal * profile * 2.3;
  vec3 center = scene(projected);
  vec3 color = vec3(scene(projected + dispersion).r, center.g, scene(projected - dispersion).b);
  float light = dot(normal, normalize(vec2(-0.75, -1.0)));
  float glint = exp(-pow((depth - 1.2) / 1.25, 2.0));
  float shade = exp(-pow((depth - 4.4) / 3.8, 2.0));
  vec3 rim = mix(vec3(0.72, 0.90, 1.0), vec3(1.0), max(light, 0.0));
  color *= 1.0 - shade * (0.11 + 0.08 * max(-light, 0.0));
  color = mix(color, rim, glint * (0.07 + 0.52 * max(light, 0.0) + 0.28 * max(-light, 0.0)));
  fragColor = vec4(color, 1.0);
}
