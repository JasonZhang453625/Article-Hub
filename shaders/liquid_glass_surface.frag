#version 460 core
#include <flutter/runtime_effect.glsl>

// Universal Liquid Glass surface shader for Flutter Canvas (Android, iOS, Windows, Web).
// Supports three modes via uSurface.a:
//   0.0 = Tinted glass (full 3D optical bevel, rim, Fresnel, inner shading, caustic, glow, shadow)
//   1.0 = Clear refracting glass sampling a captured backdrop scene (uBackdrop)
//   2.0 = Translucent clear optical glass (renders tint, specular rim, Fresnel, inner shading,
//         caustic, glow, light, outline, and shadow with premultiplied alpha over any backdrop)

uniform vec2 uSize;        // 0, 1: full canvas size (dp)
uniform vec2 uCenter;      // 2, 3: body center in canvas coords (dp)
uniform vec2 uHalf;        // 4, 5: body half-size (dp)
uniform float uRadius;     // 6: corner radius (dp)
uniform float uUnit;       // 7: dp per design unit (restHeight / 120.0)
uniform vec4 uDrop;        // 8..11: gooey droplet relative to uCenter (dp): xy, r, bridgeK
uniform vec4 uColor;       // 12..15: rgb = glass color/tint, a = frost/tint cover (0..1)
uniform vec4 uSurface;     // 16..19: rgb = surrounding surface color, a = mode (0, 1, 2)
uniform vec4 uOptics;      // 20..23: x = bevel, y = refract, z = dispersion, w = edgeClear(m0) / saturation(m1)
uniform vec4 uLighting;    // 24..27: x = rim, y = topRefl, z = inner, w = caustic
uniform vec4 uShadow;      // 28..31: x = opacity, y = softness, z = offset, w = flush (0 or 1)
uniform vec4 uOutline;     // 32..35: rgb = outline color, a = outline alpha
uniform vec4 uGlow;        // 36..39: xy = local glow center (design units), z = radius, w = amount
uniform vec4 uLight;       // 40..43: xy = local pointer light center (design units), z = radius, w = strength
uniform vec4 uLightDir;    // 44..47: xy = light dir, z = lean, w = outlineWidth (dp)
uniform vec4 uSceneMap;    // 48..51: xy = origin in scene dp, zw = scene size dp
uniform vec4 uSceneAxis;   // 52..55: xy = xAxis, zw = yAxis
uniform vec4 uExtra;       // 56..59: x = magnify, y = bendCurve, z = frostBlur (dp), w = bendDepth
uniform vec2 uCenterFrost; // 60..61: blur (dp) and tint cover behind the icon

uniform sampler2D uBackdrop;
out vec4 fragColor;

float dim1(float k) {
  return pow(clamp(k, 0.0, 1.0), 1.0 / 2.2);
}

vec3 dim3(vec3 k) {
  return pow(clamp(k, 0.0, 1.0), vec3(1.0 / 2.2));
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

vec3 sampleScene(vec2 canvasDp) {
  vec2 scenePos = uSceneMap.xy + canvasDp.x * uSceneAxis.xy + canvasDp.y * uSceneAxis.zw;
  vec2 uv = clamp(scenePos / max(uSceneMap.zw, vec2(1.0)), vec2(0.001), vec2(0.999));
  vec4 c = texture(uBackdrop, uv);
  return c.rgb + (1.0 - c.a) * uSurface.rgb;
}

vec3 frostedScene(vec2 canvasDp, float sigmaDp) {
  vec3 sum = vec3(0.0);
  float total = 0.0;
  for (int i = 0; i < 32; i++) {
    float f = float(i) + 0.5;
    float r = sqrt(f / 32.0) * 2.1 * sigmaDp;
    float a = f * 2.39996323;
    float w = exp(-0.5 * (r * r) / max(sigmaDp * sigmaDp, 0.01));
    sum += sampleScene(canvasDp + r * vec2(cos(a), sin(a))) * w;
    total += w;
  }
  return sum / max(total, 0.001);
}

void main() {
  vec2 px = FlutterFragCoord().xy;
  float unit = max(uUnit, 0.01);
  vec2 local = (px - uCenter) / unit;
  vec2 halfD = max(uHalf / unit, vec2(1.0));
  float radD = min(uRadius / unit, min(halfD.x, halfD.y));
  vec4 dropD = uDrop / unit;

  float dist = shape(local, halfD, radD, dropD);
  float aa = 0.85 / unit;
  float mask = 1.0 - smoothstep(-aa, aa, dist);

  // Two-layer soft drop shadow outside the glass.
  float ny = local.y / halfD.y;
  float nx = local.x / halfD.x;
  float vFade = smoothstep(-0.1, 0.9, ny) * 0.92 + 0.08;
  float outside = mix(smoothstep(-4.0, 14.0, dist), 1.0, uShadow.w);
  float nearSh = 1.0 - smoothstep(-6.0, max(uShadow.y, 1.0), shape(local - vec2(0.0, uShadow.z), halfD, radD, dropD));
  float farSh = 1.0 - smoothstep(-10.0, max(uShadow.y * 1.5, 1.5), shape(local - vec2(0.0, uShadow.z * 1.6), halfD, radD, dropD));
  float borderFade = min(min(px.x, px.y), min(uSize.x - px.x, uSize.y - px.y));
  float sh = clamp((nearSh + farSh) * uShadow.x * vFade * outside, 0.0, 0.85) * smoothstep(0.0, 10.0, borderFade);
  vec4 outsideCol = vec4(0.0, 0.0, 0.0, 1.0 - dim1(1.0 - sh));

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
  // Keep the refracting rim clear and soften the background behind the icon.
  vec2 frost = mix(uCenterFrost, vec2(uExtra.z, uColor.a), edge);
  vec2 dir = normalize(vec2(
    shape(local + vec2(e, 0.0), halfD, radD, dropD) - dist,
    shape(local + vec2(0.0, e), halfD, radD, dropD) - dist
  ) + 1e-5);

  float mode = uSurface.a;
  float outAlpha = 1.0;
  vec3 glass;

  if (mode < 0.5) {
    // Mode 0: Tinted glass — solid semantic color thinning slightly toward the rim.
    glass = mix(uSurface.rgb, uColor.rgb, 1.0 - edge * uOptics.w);
  } else if (mode < 1.5) {
    // Mode 1: Clear refracting glass sampling captured scene texture.
    float bendCurve = max(uExtra.y, 0.5);
    vec2 magnified = local / (uExtra.x * h + 1.0);
    vec2 bendD = -dir * uOptics.y * pow(edge, bendCurve);
    vec2 sampleDp = uCenter + (magnified + bendD) * unit;
    vec2 splitDp = bendD * uOptics.z * 0.35 * unit;

    if (frost.x > 0.25) {
      glass = frostedScene(sampleDp, frost.x);
    } else if (length(splitDp) > 0.15) {
      glass = vec3(
        sampleScene(sampleDp + splitDp).r,
        sampleScene(sampleDp).g,
        sampleScene(sampleDp - splitDp).b
      );
    } else {
      glass = sampleScene(sampleDp);
    }
    if (abs(uOptics.w - 1.0) > 0.01) {
      float luma = dot(glass, vec3(0.2126, 0.7152, 0.0722));
      glass = max(mix(vec3(luma), glass, uOptics.w), 0.0);
    }
  } else {
    // Mode 2: Translucent clear optical glass over an arbitrary live backdrop.
    glass = mix(uSurface.rgb, uColor.rgb, clamp(frost.y, 0.0, 1.0));
    outAlpha = clamp(frost.y * 0.86 + edge * 0.20, 0.18, 0.96);
  }

  // Top reflection.
  float top = (1.0 - smoothstep(-0.05, 0.75, ny)) * (1.0 - nx * 0.12) * uLighting.y * 0.6;
  glass *= dim3(1.0 - vec3(1.0, 1.0, 0.72) * top);

  if (mode >= 0.5 && mode < 1.5) {
    glass = mix(glass, uColor.rgb, clamp(frost.y, 0.0, 1.0));
  }

  // Three-layer inner shading.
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

  // Specular rim light + Fresnel.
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
  float rimSpec = rimLine * rimDir * uLighting.x + fresnel * front * 0.28 * step(0.001, uLighting.x);
  glass += rimCol * rimSpec;

  // Press glow (GLOW).
  if (uGlow.w > 0.001) {
    vec2 gd = (local - uGlow.xy) / max(uGlow.z, 1.0);
    float glowAt = uGlow.w * exp(-dot(gd, gd));
    float glassL = max(dot(glass, vec3(0.2126, 0.7152, 0.0722)), 1e-4);
    glass *= pow(glassL, 1.0 / (1.0 + glowAt)) / glassL;
  }

  // Pointer light (LIGHT).
  if (uLight.w > 0.001) {
    float white = uLight.w * max(1.0 - length(local - uLight.xy) / max(uLight.z, 1.0), 0.0);
    glass = mix(glass, vec3(1.0), min(white, 1.0));
  }

  // Warm bottom caustic.
  glass += vec3(1.0, 0.92, 0.86) * smoothstep(0.72, 0.98, depth) * down * uLighting.w;

  // Optional hairline outline on the very edge.
  if (uOutline.a > 0.001 && uLightDir.w > 0.001) {
    float ow = uLightDir.w / unit;
    float edgeLine = smoothstep(-ow - aa, -ow + aa, dist) * uOutline.a;
    glass = mix(glass, uOutline.rgb, edgeLine);
    if (mode >= 1.5) outAlpha = max(outAlpha, edgeLine);
  }

  if (mode >= 1.5) {
    outAlpha = clamp(outAlpha + rimSpec * 0.65, 0.0, 1.0);
  }

  vec3 clampedGlass = clamp(glass, 0.0, 1.0);
  // Premultiplied alpha output for Flutter Canvas.
  vec4 insideCol = vec4(clampedGlass * outAlpha, outAlpha);
  fragColor = mix(outsideCol, insideCol, mask);
}
