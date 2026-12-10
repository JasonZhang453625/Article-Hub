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
  float bevel = smoothstep(0.0, 1.0, 1.0 - abs(radius - distance) / (radius * 0.42));
  vec2 refracted = pixel - normal * bevel * radius * uStrength;
  float softening = max(0.8, radius * 0.055);
  fragColor = sampleBackdrop(refracted) * 0.40
    + (sampleBackdrop(refracted + vec2(softening, 0.0))
      + sampleBackdrop(refracted - vec2(softening, 0.0))
      + sampleBackdrop(refracted + vec2(0.0, softening))
      + sampleBackdrop(refracted - vec2(0.0, softening))) * 0.15;
}
