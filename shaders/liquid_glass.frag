#version 460 core
#include <flutter/runtime_effect.glsl>

// Liquid Glass real-time backdrop filter shader for Impeller (ImageFilter.shader).
// Faithfully implements the optical model of liquidglass.onemorethink.dev:
// SDF rounded-rect + optional gooey smooth-union droplet, bevel height-field normal,
// edge-band refraction with chromatic dispersion and optional frost blur, top
// reflection, 3-band inner shading, Fresnel + directional rim light, warm bottom
// caustic, luminance-preserving press glow, pointer light, hairline outline, and
// soft two-layer drop shadow.

// Uniforms 0..1 are automatically set by Flutter to the backdrop texture size (px).
uniform vec2 uSize;
// Logical canvas size (dp) matching Flutter layout bounds.
uniform vec2 uLogicalSize;
// Lens center (dp) and half-size (dp) inside logical canvas.
uniform vec2 uCenter;
uniform vec2 uHalf;
// Corner radius (dp) and design unit (restHeight / 120.0).
uniform float uRadius;
uniform float uUnit;
// Optional gooey droplet relative to uCenter (dp): xy = offset, z = radius, w = bridgeK.
uniform vec4 uDrop;
// Material: rgb = tint color, a = tint/frost cover (0..1).
uniform vec4 uColor;
// Surface & mode: rgb = fallback surface color, a = unused (reserved).
uniform vec4 uSurface;
// Optics (design units): x = bevel, y = refract, z = dispersion, w = saturation.
uniform vec4 uOptics;
// Lighting: x = rim, y = topRefl, z = inner, w = caustic.
uniform vec4 uLighting;
// Shadow (design units): x = opacity, y = softness, z = offset, w = flush (0 or 1).
uniform vec4 uShadow;
// Outline: rgb = color, a = alpha.
uniform vec4 uOutline;
// Press glow (design units relative to center): xy = pos, z = radius, w = amount.
uniform vec4 uGlow;
// Pointer light (design units relative to center): xy = pos, z = radius, w = strength.
uniform vec4 uLight;
// Light direction & outline width: xy = dir, z = lean (0..0.4), w = outlineWidth (dp).
uniform vec4 uLightDir;
// Extra refraction parameters: x = magnify, y = bendCurve, z = frostBlur (dp), w = bendDepth.
uniform vec4 uExtra;

uniform sampler2D uBackdrop;
out vec4 fragColor;

float dim1(float k) {
  return pow(clamp(k, 0.0, 1.0), 1.0 / 2.2);
}

vec3 dim3(vec3 k) {
  return pow(clamp(k, 0.0, 1.0), vec3(1.0 / 2.2));
}

vec4 sampleBackdropLogical(vec2 logicalPx) {
  vec2 uv = clamp(logicalPx / max(uLogicalSize, vec2(1.0)), vec2(0.001), vec2(0.999));
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return texture(uBackdrop, uv);
}

vec3 sampleBackdropRgb(vec2 logicalPx) {
  vec4 c = sampleBackdropLogical(logicalPx);
  return c.rgb + (1.0 - c.a) * uSurface.rgb;
}

float roundRect(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + r;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float melt(float a, float b, float k) {
  float h = clamp(0.5 + 0.5 * (a - b) / k, 0.0, 1.0);
  return mix(a, b, h) - k * h * (1.0 - h);
}

float shape(vec2 p, vec2 halfD, float radD, vec4 dropD) {
  float body = roundRect(p, halfD, radD);
  if (dropD.z > 0.001) {
    float d = length(p - dropD.xy) - dropD.z;
    body = melt(d, body, max(dropD.w, 0.001));
  }
  return body;
}

float bevelHeight(vec2 p, float bevel, vec2 halfD, float radD, vec4 dropD) {
  float t = pow(clamp(-shape(p, halfD, radD, dropD) / max(bevel, 1.0), 0.0, 1.0), 1.0 / 1.4);
  return sqrt(max(1.0 - (1.0 - t) * (1.0 - t), 0.0));
}

// Lightweight 12-tap golden-angle gaussian blur for frosted clear glass.
vec3 frostedSample(vec2 logicalPx, float sigmaDp) {
  vec3 sum = vec3(0.0);
  float total = 0.0;
  for (int i = 0; i < 12; i++) {
    float f = float(i) + 0.5;
    float r = sqrt(f / 12.0) * 2.1 * sigmaDp;
    float a = f * 2.39996323;
    float w = exp(-0.5 * (r * r) / max(sigmaDp * sigmaDp, 0.01));
    sum += sampleBackdropRgb(logicalPx + r * vec2(cos(a), sin(a))) * w;
    total += w;
  }
  return sum / max(total, 0.001);
}

void main() {
  vec2 safeSize = max(uSize, vec2(1.0));
  vec2 px = (FlutterFragCoord().xy / safeSize) * uLogicalSize;
  float unit = max(uUnit, 0.01);
  vec2 local = (px - uCenter) / unit;
  vec2 halfD = max(uHalf / unit, vec2(1.0));
  float radD = min(uRadius / unit, min(halfD.x, halfD.y));
  vec4 dropD = uDrop / unit;

  float dist = shape(local, halfD, radD, dropD);
  float aa = 0.85 / unit;
  float mask = 1.0 - smoothstep(-aa, aa, dist);

  // Drop shadow outside the glass body, composited cleanly onto the live backdrop.
  float ny = local.y / halfD.y;
  float nx = local.x / halfD.x;
  float vFade = smoothstep(-0.1, 0.9, ny) * 0.92 + 0.08;
  float outside = mix(smoothstep(-4.0, 14.0, dist), 1.0, uShadow.w);
  float nearSh = 1.0 - smoothstep(-6.0, max(uShadow.y, 1.0), shape(local - vec2(0.0, uShadow.z), halfD, radD, dropD));
  float farSh = 1.0 - smoothstep(-10.0, max(uShadow.y * 1.5, 1.5), shape(local - vec2(0.0, uShadow.z * 1.6), halfD, radD, dropD));
  float borderFade = min(min(px.x, px.y), min(uLogicalSize.x - px.x, uLogicalSize.y - px.y));
  float sh = clamp((nearSh + farSh) * uShadow.x * vFade * outside, 0.0, 0.85) * smoothstep(0.0, 10.0, borderFade);
  float shAlpha = 1.0 - dim1(1.0 - sh);

  vec4 bg = sampleBackdropLogical(px);
  vec4 outsideCol = vec4(bg.rgb * (1.0 - shAlpha), clamp(bg.a + shAlpha * (1.0 - bg.a), 0.0, 1.0));

  if (mask <= 0.001) {
    fragColor = outsideCol;
    return;
  }

  float bevel = max(uOptics.x, 2.0);
  float e = 1.25;
  float h = bevelHeight(local, bevel, halfD, radD, dropD);
  vec2 grad = vec2(
    bevelHeight(local + vec2(e, 0.0), bevel, halfD, radD, dropD) - h,
    bevelHeight(local + vec2(0.0, e), bevel, halfD, radD, dropD) - h
  ) / e;
  vec3 normal = normalize(vec3(-grad * 42.0, 1.0));
  float depth = clamp(1.0 - h, 0.0, 1.0);
  float edgeBand = 0.35 * max(uExtra.w, 0.1);
  float edge = 1.0 - smoothstep(0.0, bevel * edgeBand, -dist);
  vec2 dir = normalize(vec2(
    shape(local + vec2(e, 0.0), halfD, radD, dropD) - dist,
    shape(local + vec2(0.0, e), halfD, radD, dropD) - dist
  ) + 1e-5);

  // Edge refraction + center magnification + chromatic dispersion + optional frost blur.
  float bendCurve = max(uExtra.y, 0.5);
  vec2 magnified = local / (uExtra.x * h + 1.0);
  vec2 bendD = -dir * uOptics.y * pow(edge, bendCurve);
  vec2 sampleDp = uCenter + (magnified + bendD) * unit;
  vec2 splitDp = bendD * uOptics.z * 0.35 * unit;

  vec3 glass;
  if (uExtra.z > 0.25) {
    glass = frostedSample(sampleDp, uExtra.z);
  } else if (length(splitDp) > 0.15) {
    glass = vec3(
      sampleBackdropRgb(sampleDp + splitDp).r,
      sampleBackdropRgb(sampleDp).g,
      sampleBackdropRgb(sampleDp - splitDp).b
    );
  } else {
    glass = sampleBackdropRgb(sampleDp);
  }

  // Vibrancy / saturation boost for what shows through the glass.
  if (abs(uOptics.w - 1.0) > 0.01) {
    float luma = dot(glass, vec3(0.2126, 0.7152, 0.0722));
    glass = max(mix(vec3(luma), glass, uOptics.w), 0.0);
  }

  // Top reflection (cool subtle overhead darkening giving glass thickness).
  float top = (1.0 - smoothstep(-0.05, 0.75, ny)) * (1.0 - nx * 0.12) * uLighting.y * 0.6;
  glass *= dim3(1.0 - vec3(1.0, 1.0, 0.72) * top);

  // Tint / frost cover blend.
  glass = mix(glass, uColor.rgb, clamp(uColor.a, 0.0, 1.0));

  // Three-layer inner shading (rim depth bands).
  float up = clamp(-dir.y, 0.0, 1.0);
  float right = clamp(dir.x, 0.0, 1.0);
  float left = clamp(-dir.x, 0.0, 1.0);
  float down = clamp(dir.y, 0.0, 1.0);
  float inner = uLighting.z;
  float innerBand = smoothstep(bevel * -0.19, bevel * -0.024, dist);
  glass *= dim1(1.0 - innerBand * (up + left * 0.6 + right * 0.3 + down * 0.15) * inner * 2.2);
  float deepBand = smoothstep(bevel * -0.73, bevel * -0.13, dist);
  glass *= dim1(1.0 - deepBand * left * inner * 2.0);
  float hx = (dist + bevel * 0.45) / max(bevel * 0.26, 1.0);
  float ring = exp(-hx * hx);
  glass *= dim1(1.0 - ring * (right * 0.9 + up * 0.5 + left * 0.4 + down * 0.3) * inner * 1.5);

  // Specular rim light + Fresnel (studio lighting + subtle cursor lean).
  float fresnel = pow(clamp(1.0 - normal.z, 0.0, 1.0), 6.0);
  float rimW = max(1.1 / unit, 1.0);
  float rimLine = 1.0 - smoothstep(0.0, rimW * 1.6, abs(dist + rimW * 1.8));
  float fall = exp(-(local.y / 30.0) * (local.y / 30.0));
  float studio = right * right * fall * 0.9 + down * down * 0.2 + left * left * 0.55;
  float lightCos = dot(dir, uLightDir.xy);
  float facing = clamp(lightCos, 0.0, 1.0);
  float away = clamp(-lightCos, 0.0, 1.0);
  float aimed = facing * facing * 0.9 + away * away * 0.55;
  float lean = uLightDir.z;
  float rimDir = mix(studio, aimed, lean);
  float front = mix(right, facing, lean);
  float back = mix(left, away, lean);
  vec3 rimCol = mix(vec3(1.0), vec3(0.88, 0.93, 1.0) * 0.65, back * 0.75);
  glass += rimCol * (rimLine * rimDir * uLighting.x + fresnel * front * 0.28 * step(0.001, uLighting.x));

  // Press glow (GLOW): brightens luminance while preserving hue.
  if (uGlow.w > 0.001) {
    vec2 gd = (local - uGlow.xy) / max(uGlow.z, 1.0);
    float glowAt = uGlow.w * exp(-dot(gd, gd));
    float glassL = max(dot(glass, vec3(0.2126, 0.7152, 0.0722)), 1e-4);
    glass *= pow(glassL, 1.0 / (1.0 + glowAt)) / glassL;
  }

  // Pointer light (LIGHT): soft white radial highlight under press point.
  if (uLight.w > 0.001) {
    float white = uLight.w * max(1.0 - length(local - uLight.xy) / max(uLight.z, 1.0), 0.0);
    glass = mix(glass, vec3(1.0), min(white, 1.0));
  }

  // Warm caustic gathering inside bottom edge.
  glass += vec3(1.0, 0.92, 0.86) * smoothstep(0.72, 0.98, depth) * down * uLighting.w;

  // Optional crisp hairline outline on the very edge.
  if (uOutline.a > 0.001 && uLightDir.w > 0.001) {
    float ow = uLightDir.w / unit;
    glass = mix(glass, uOutline.rgb, smoothstep(-ow - aa, -ow + aa, dist) * uOutline.a);
  }

  vec4 insideCol = vec4(clamp(glass, 0.0, 1.0), 1.0);
  fragColor = mix(outsideCol, insideCol, mask);
}
