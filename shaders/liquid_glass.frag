#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uStrength;
uniform sampler2D uBackdrop;
out vec4 fragColor;

vec4 sampleBackdrop(vec2 pixel) {
  vec2 uv = clamp(pixel / uSize, 0.5 / uSize, 1.0 - 0.5 / uSize);
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return texture(uBackdrop, uv);
}

void main() {
  vec2 pixel = FlutterFragCoord().xy;
  vec2 center = uSize * 0.5;
  float radius = min(center.x, center.y);
  vec2 offset = pixel - center;
  vec2 axis = max(center - radius, vec2(0.0));
  vec2 radial = offset - clamp(offset, -axis, axis);
  float distance = length(radial);
  vec2 normal = radial / max(distance, 0.001);
  float depth = radius - distance;
  float bevel = pow(clamp(1.0 - depth / (radius * 0.82), 0.0, 1.0), 1.55);
  vec2 refracted = center + offset * 0.94 - normal * bevel * radius * uStrength;
  vec2 separation = normal * bevel * max(1.0, radius * 0.05);
  vec4 middle = sampleBackdrop(refracted);
  vec3 color = vec3(sampleBackdrop(refracted + separation).r, middle.g,
    sampleBackdrop(refracted - separation).b);
  float rim = exp(-pow((depth - max(1.0, radius * 0.04)) / max(1.0, radius * 0.04), 2.0));
  float direction = dot(normal, normalize(vec2(-0.75, -1.0)));
  color = mix(color, vec3(middle.a), rim * (0.07 + 0.45 * max(direction, 0.0) + 0.20 * max(-direction, 0.0)));
  fragColor = vec4(color, middle.a);
}
