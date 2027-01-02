package app.piko.piko

/**
 * Fragment shader bodies for the effect stack. Each body defines `vec4 fx(vec2 uv, vec4 c)`, where c is the
 * source pixel. [fragment] adds the shared prelude. Every effect is neutral at uAmount == 0.
 */
object ShaderLib {
    const val VERTEX = """
attribute vec4 aFramePosition;
varying vec2 vTexSamplingCoord;
void main() {
  gl_Position = aFramePosition;
  vTexSamplingCoord = aFramePosition.xy * 0.5 + 0.5;
}
"""

    private const val PRELUDE = """
precision highp float;
varying vec2 vTexSamplingCoord;
uniform sampler2D uTexSampler;
uniform float uAmount;
uniform float uP2;
uniform float uTime;
uniform vec2 uRes;
const float PI = 3.14159265;
vec4 T(vec2 p) { return texture2D(uTexSampler, clamp(p, 0.0, 1.0)); }
float luma(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
vec2 rot(vec2 p, float a) { float s = sin(a), k = cos(a); return vec2(k * p.x - s * p.y, s * p.x + k * p.y); }
"""

    private const val MAIN = """
void main() {
  vec2 uv = vTexSamplingCoord;
  vec4 c = T(uv);
  vec4 o = fx(uv, c);
  // Reads every uniform so the driver cannot drop one an effect happens not to use (it is always 0).
  float keep = step(1.0e9, uAmount + uP2 + uTime + uRes.x + uRes.y);
  gl_FragColor = vec4(clamp(o.rgb, 0.0, 1.0), 1.0 + keep);
}
"""

    private const val BLUR9 = """
vec3 blurTaps(vec2 uv, vec2 step) {
  vec3 s = T(uv).rgb * 0.2;
  s += (T(uv + step).rgb + T(uv - step).rgb) * 0.15;
  s += (T(uv + step * 2.0).rgb + T(uv - step * 2.0).rgb) * 0.12;
  s += (T(uv + step * 3.0).rgb + T(uv - step * 3.0).rgb) * 0.09;
  s += (T(uv + step * 4.0).rgb + T(uv - step * 4.0).rgb) * 0.04;
  return s;
}
vec3 ringGlow(vec2 uv, float r, float thr) {
  vec3 s = vec3(0.0);
  for (int i = 0; i < 12; i++) {
    float a = float(i) * PI / 6.0;
    vec3 t = T(uv + vec2(cos(a), sin(a)) * r * vec2(uRes.y / uRes.x, 1.0)).rgb;
    s += max(t - thr, 0.0);
    vec3 u = T(uv + vec2(cos(a), sin(a)) * r * 2.0 * vec2(uRes.y / uRes.x, 1.0)).rgb;
    s += max(u - thr, 0.0);
  }
  return s / 24.0;
}
"""

    val DEFS: Map<String, String> = mapOf(
        // ---- Blur
        "pixelate" to """
vec4 fx(vec2 uv, vec4 c) {
  vec2 n = uRes / (1.0 + uAmount * 48.0);
  return mix(c, T((floor(uv * n) + 0.5) / n), 1.0);
}""",
        "directionalBlur" to """
vec4 fx(vec2 uv, vec4 c) {
  float ang = uP2 * PI;
  vec2 d = vec2(cos(ang), sin(ang)) * uAmount * 0.012 * vec2(uRes.y / uRes.x, 1.0);
  return vec4(blurTaps(uv, d), 1.0);
}""",
        "zoomBlur" to """
vec4 fx(vec2 uv, vec4 c) {
  vec2 d = (uv - 0.5) * uAmount * 0.04;
  return vec4(blurTaps(uv, d), 1.0);
}""",
        "tiltShift" to """
vec4 fx(vec2 uv, vec4 c) {
  float band = abs(uv.y - 0.5);
  float k = smoothstep(0.08 + uP2 * 0.2, 0.5, band) * uAmount;
  vec3 b = blurTaps(uv, vec2(0.0, k * 0.012));
  b = (b + blurTaps(uv, vec2(k * 0.012 * uRes.y / uRes.x, 0.0))) * 0.5;
  return vec4(mix(c.rgb, b, smoothstep(0.0, 0.2, k)), 1.0);
}""",
        "denoise" to """
vec4 fx(vec2 uv, vec4 c) {
  vec2 px = 1.0 / uRes;
  vec3 sum = c.rgb;
  float wsum = 1.0;
  for (int i = -2; i <= 2; i++) {
    for (int j = -2; j <= 2; j++) {
      vec3 t = T(uv + vec2(float(i), float(j)) * px * 1.5).rgb;
      vec3 d = t - c.rgb;
      float w = exp(-dot(d, d) * (80.0 - uP2 * 70.0));
      sum += t * w;
      wsum += w;
    }
  }
  return vec4(mix(c.rgb, sum / wsum, uAmount), 1.0);
}""",
        // ---- Cinematic
        "bloom" to """
vec4 fx(vec2 uv, vec4 c) {
  vec3 g = ringGlow(uv, 0.012 + uP2 * 0.02, 0.55);
  return vec4(c.rgb + g * uAmount * 3.0, 1.0);
}""",
        "glow" to """
vec4 fx(vec2 uv, vec4 c) {
  vec3 g = ringGlow(uv, 0.01 + uP2 * 0.03, 0.0);
  return vec4(mix(c.rgb, 1.0 - (1.0 - c.rgb) * (1.0 - g * 0.7), uAmount), 1.0);
}""",
        "halation" to """
vec4 fx(vec2 uv, vec4 c) {
  vec3 g = ringGlow(uv, 0.014 + uP2 * 0.02, 0.7);
  return vec4(c.rgb + vec3(1.0, 0.25, 0.08) * luma(g) * uAmount * 6.0, 1.0);
}""",
        "anamorphic" to """
vec4 fx(vec2 uv, vec4 c) {
  vec3 s = vec3(0.0);
  for (int i = -8; i <= 8; i++) {
    float f = float(i);
    vec3 t = T(uv + vec2(f * 0.012 * (0.5 + uP2), 0.0)).rgb;
    s += max(t - 0.65, 0.0) * (1.0 - abs(f) / 9.0);
  }
  return vec4(c.rgb + vec3(0.55, 0.75, 1.0) * s * uAmount * 0.9, 1.0);
}""",
        "chromaticAberration" to """
vec4 fx(vec2 uv, vec4 c) {
  vec2 d = (uv - 0.5) * uAmount * 0.05;
  return vec4(T(uv + d).r, c.g, T(uv - d).b, 1.0);
}""",
        "filmFlicker" to """
vec4 fx(vec2 uv, vec4 c) {
  float n = hash(vec2(floor(uTime * (8.0 + uP2 * 24.0)), 1.0)) * 2.0 - 1.0;
  return vec4(c.rgb * (1.0 + n * uAmount * 0.3), 1.0);
}""",
        "filmDamage" to """
vec4 fx(vec2 uv, vec4 c) {
  float f = floor(uTime * 12.0);
  float scratch = step(0.996 - uP2 * 0.004, hash(vec2(floor(uv.x * uRes.x * 0.35), f)));
  scratch *= step(0.3, hash(vec2(f, 7.0)));
  vec2 cell = floor(uv * uRes / 3.0);
  float dust = step(0.9985 - uP2 * 0.0012, hash(cell + f * 13.0));
  vec3 col = c.rgb + vec3(scratch * 0.6) * uAmount;
  col = mix(col, vec3(0.05), dust * uAmount);
  return vec4(col, 1.0);
}""",
        "letterbox" to """
vec4 fx(vec2 uv, vec4 c) {
  float bar = uAmount * 0.3;
  float inside = step(bar, uv.y) * step(uv.y, 1.0 - bar);
  return vec4(c.rgb * inside, 1.0);
}""",
        // ---- Stylised
        "vhs" to """
vec4 fx(vec2 uv, vec4 c) {
  float line = floor(uv.y * uRes.y * 0.5);
  float jit = (hash(vec2(line, floor(uTime * 20.0))) - 0.5) * 0.012 * uAmount * step(0.97 - uP2 * 0.2, hash(vec2(line * 0.1, floor(uTime * 6.0))));
  vec2 p = vec2(uv.x + jit, uv.y);
  vec3 col = vec3(T(p + vec2(0.004 * uAmount, 0.0)).r, T(p).g, T(p - vec2(0.004 * uAmount, 0.0)).b);
  col *= 1.0 - 0.18 * uAmount * (0.5 + 0.5 * sin(uv.y * uRes.y * PI));
  col += (hash(uv * uRes + uTime) - 0.5) * 0.12 * uAmount;
  col = mix(vec3(luma(col)), col, 1.0 - 0.25 * uAmount);
  return vec4(col, 1.0);
}""",
        "rgbSplit" to """
vec4 fx(vec2 uv, vec4 c) {
  float ang = uP2 * 2.0 * PI;
  vec2 d = vec2(cos(ang), sin(ang)) * uAmount * 0.03 * vec2(uRes.y / uRes.x, 1.0);
  return vec4(T(uv + d).r, c.g, T(uv - d).b, 1.0);
}""",
        "posterize" to """
vec4 fx(vec2 uv, vec4 c) {
  float n = mix(32.0, 3.0, uAmount);
  return vec4(floor(c.rgb * n + 0.5) / n, 1.0);
}""",
        "duotone" to """
vec4 fx(vec2 uv, vec4 c) {
  vec3 hi = 0.55 + 0.45 * cos(6.28318 * (uP2 + vec3(0.0, 0.33, 0.67)));
  vec3 lo = hi.gbr * 0.12;
  vec3 d = mix(lo, hi, smoothstep(0.05, 0.95, luma(c.rgb)));
  return vec4(mix(c.rgb, d, uAmount), 1.0);
}""",
        "edges" to """
float lumAt(vec2 p) { return luma(T(p).rgb); }
vec4 fx(vec2 uv, vec4 c) {
  vec2 px = 1.0 / uRes;
  float tl = lumAt(uv + vec2(-px.x, px.y)), t = lumAt(uv + vec2(0.0, px.y)), tr = lumAt(uv + px);
  float l = lumAt(uv - vec2(px.x, 0.0)), r = lumAt(uv + vec2(px.x, 0.0));
  float bl = lumAt(uv - px), b = lumAt(uv - vec2(0.0, px.y)), br = lumAt(uv + vec2(px.x, -px.y));
  float gx = -tl - 2.0 * l - bl + tr + 2.0 * r + br;
  float gy = -tl - 2.0 * t - tr + bl + 2.0 * b + br;
  float e = clamp(length(vec2(gx, gy)) * (1.0 + uP2 * 3.0), 0.0, 1.0);
  return vec4(mix(c.rgb, vec3(e), uAmount), 1.0);
}""",
        "sketch" to """
float lumAt(vec2 p) { return luma(T(p).rgb); }
vec4 fx(vec2 uv, vec4 c) {
  vec2 px = 1.0 / uRes;
  float tl = lumAt(uv + vec2(-px.x, px.y)), t = lumAt(uv + vec2(0.0, px.y)), tr = lumAt(uv + px);
  float l = lumAt(uv - vec2(px.x, 0.0)), r = lumAt(uv + vec2(px.x, 0.0));
  float bl = lumAt(uv - px), b = lumAt(uv - vec2(0.0, px.y)), br = lumAt(uv + vec2(px.x, -px.y));
  float gx = -tl - 2.0 * l - bl + tr + 2.0 * r + br;
  float gy = -tl - 2.0 * t - tr + bl + 2.0 * b + br;
  float e = clamp(length(vec2(gx, gy)) * (2.0 + uP2 * 4.0), 0.0, 1.0);
  float shade = 1.0 - e;
  vec3 paper = vec3(0.96, 0.95, 0.92) * (0.75 + 0.25 * shade) * (0.85 + 0.15 * luma(c.rgb));
  return vec4(mix(c.rgb, paper * shade, uAmount), 1.0);
}""",
        "cartoon" to """
float lumAt(vec2 p) { return luma(T(p).rgb); }
vec4 fx(vec2 uv, vec4 c) {
  vec2 px = 1.0 / uRes;
  float tl = lumAt(uv + vec2(-px.x, px.y)), t = lumAt(uv + vec2(0.0, px.y)), tr = lumAt(uv + px);
  float l = lumAt(uv - vec2(px.x, 0.0)), r = lumAt(uv + vec2(px.x, 0.0));
  float bl = lumAt(uv - px), b = lumAt(uv - vec2(0.0, px.y)), br = lumAt(uv + vec2(px.x, -px.y));
  float gx = -tl - 2.0 * l - bl + tr + 2.0 * r + br;
  float gy = -tl - 2.0 * t - tr + bl + 2.0 * b + br;
  float e = clamp(length(vec2(gx, gy)) * (2.0 + uP2 * 4.0), 0.0, 1.0);
  vec3 q = floor(c.rgb * 5.0 + 0.5) / 5.0;
  vec3 col = mix(q, q * 0.15, step(0.35, e));
  return vec4(mix(c.rgb, col, uAmount), 1.0);
}""",
        "digitalGlitch" to """
vec4 fx(vec2 uv, vec4 c) {
  float step_ = floor(uTime * (6.0 + uP2 * 10.0));
  vec2 cell = floor(uv * vec2(1.0, 14.0));
  float on = step(1.0 - uAmount * 0.5, hash(cell + step_));
  float off = (hash(cell + step_ * 3.0) - 0.5) * 0.15 * on;
  vec3 col = vec3(T(uv + vec2(off + 0.01 * on, 0.0)).r, T(uv + vec2(off, 0.0)).g, T(uv + vec2(off - 0.01 * on, 0.0)).b);
  return vec4(col, 1.0);
}""",
        // ---- Distortion
        "wave" to """
vec4 fx(vec2 uv, vec4 c) {
  vec2 p = uv + vec2(sin(uv.y * (10.0 + uP2 * 30.0) + uTime * 3.0) * uAmount * 0.03, 0.0);
  return T(p);
}""",
        "ripple" to """
vec4 fx(vec2 uv, vec4 c) {
  vec2 p = (uv - 0.5) * vec2(uRes.x / uRes.y, 1.0);
  float d = length(p);
  vec2 dir = d > 0.0001 ? p / d : vec2(0.0);
  vec2 q = uv + dir * sin(d * (20.0 + uP2 * 40.0) - uTime * 6.0) * uAmount * 0.02 * vec2(uRes.y / uRes.x, 1.0);
  return T(q);
}""",
        "fisheye" to """
vec4 fx(vec2 uv, vec4 c) {
  vec2 p = uv - 0.5;
  float r2 = dot(p, p) * 4.0;
  return T(0.5 + p * (1.0 - uAmount * 0.6 * r2));
}""",
        "bulge" to """
vec4 fx(vec2 uv, vec4 c) {
  vec2 p = (uv - 0.5) * vec2(uRes.x / uRes.y, 1.0);
  float r = length(p);
  float k = 1.0 - uAmount * 0.7 * (1.0 - smoothstep(0.0, 0.25 + uP2 * 0.35, r));
  return T(0.5 + (uv - 0.5) * k);
}""",
        "twirl" to """
vec4 fx(vec2 uv, vec4 c) {
  vec2 p = (uv - 0.5) * vec2(uRes.x / uRes.y, 1.0);
  float r = length(p);
  float a = uAmount * 6.0 * (1.0 - smoothstep(0.0, 0.3 + uP2 * 0.3, r));
  vec2 q = rot(p, a) / vec2(uRes.x / uRes.y, 1.0) + 0.5;
  return T(q);
}""",
        "mirror" to """
vec4 fx(vec2 uv, vec4 c) {
  vec2 m = uP2 < 0.5 ? vec2(uv.x > 0.5 ? 1.0 - uv.x : uv.x, uv.y) : vec2(uv.x, uv.y > 0.5 ? 1.0 - uv.y : uv.y);
  return mix(c, T(m), step(0.001, uAmount));
}""",
        "kaleidoscope" to """
vec4 fx(vec2 uv, vec4 c) {
  vec2 p = (uv - 0.5) * vec2(uRes.x / uRes.y, 1.0);
  float n = 3.0 + floor(uP2 * 7.0);
  float seg = 2.0 * PI / n;
  float a = mod(atan(p.y, p.x) + uTime * 0.2, seg);
  a = abs(a - seg * 0.5);
  vec2 q = vec2(cos(a), sin(a)) * length(p);
  vec4 k = T(q / vec2(uRes.x / uRes.y, 1.0) + 0.5);
  return mix(c, k, uAmount);
}""",
        "stretch" to """
vec4 fx(vec2 uv, vec4 c) {
  float x = (uv.x - 0.5) * 2.0;
  float nx = sign(x) * pow(abs(x), 1.0 + uAmount * 1.5);
  return T(vec2(0.5 + nx * 0.5, uv.y));
}""",
        // ---- Camera
        "cameraShake" to """
vec4 fx(vec2 uv, vec4 c) {
  float t = uTime * (10.0 + uP2 * 30.0);
  vec2 d = vec2(sin(t * 1.7) + sin(t * 3.1), cos(t * 2.3) + cos(t * 4.3)) * uAmount * 0.01;
  vec2 p = (uv - 0.5) / (1.0 + uAmount * 0.04) + 0.5 + d;
  return T(p);
}""",
        "zoomPulse" to """
vec4 fx(vec2 uv, vec4 c) {
  float beat = pow(0.5 + 0.5 * sin(uTime * 2.0 * PI * (0.5 + uP2 * 2.5)), 3.0);
  float s = 1.0 + uAmount * 0.15 * beat;
  return T((uv - 0.5) / s + 0.5);
}""",
        "strobe" to """
vec4 fx(vec2 uv, vec4 c) {
  float on = step(0.5, fract(uTime * (2.0 + uP2 * 10.0)));
  return vec4(mix(c.rgb, vec3(1.0), on * uAmount * 0.8), 1.0);
}""",
        "cameraFlash" to """
vec4 fx(vec2 uv, vec4 c) {
  float ph = fract(uTime * (0.4 + uP2 * 1.6));
  float f = exp(-ph * 10.0) * uAmount;
  return vec4(c.rgb + f, 1.0);
}""",
        // ---- Lighting
        "spotlight" to """
vec4 fx(vec2 uv, vec4 c) {
  vec2 p = (uv - 0.5) * vec2(uRes.x / uRes.y, 1.0);
  float r = length(p);
  float k = smoothstep(0.75, 0.15 + uP2 * 0.25, r);
  return vec4(c.rgb * mix(1.0, 0.25 + 0.95 * k, uAmount), 1.0);
}""",
        "lightSweep" to """
vec4 fx(vec2 uv, vec4 c) {
  float pos = fract(uTime * (0.15 + uP2 * 0.4)) * 1.6 - 0.3;
  float d = abs((uv.x + uv.y * 0.4) - pos);
  float band = smoothstep(0.18, 0.0, d);
  return vec4(c.rgb + band * uAmount * 0.6, 1.0);
}""",
        "colorLight" to """
vec4 fx(vec2 uv, vec4 c) {
  vec3 tint = 0.5 + 0.5 * cos(6.28318 * (uP2 + vec3(0.0, 0.33, 0.67)));
  float g = smoothstep(1.0, 0.0, uv.y);
  vec3 s = 1.0 - (1.0 - c.rgb) * (1.0 - tint * g * 0.8);
  return vec4(mix(c.rgb, s, uAmount), 1.0);
}""",
        // ---- Utility
        "sharpen" to """
vec4 fx(vec2 uv, vec4 c) {
  vec2 px = 1.0 / uRes;
  vec3 avg = (T(uv + vec2(px.x, 0.0)).rgb + T(uv - vec2(px.x, 0.0)).rgb + T(uv + vec2(0.0, px.y)).rgb + T(uv - vec2(0.0, px.y)).rgb) * 0.25;
  return vec4(c.rgb + (c.rgb - avg) * uAmount * 2.5, 1.0);
}""",
        "invert" to """
vec4 fx(vec2 uv, vec4 c) { return vec4(mix(c.rgb, 1.0 - c.rgb, uAmount), 1.0); }""",
        "solarize" to """
vec4 fx(vec2 uv, vec4 c) {
  float th = 0.25 + uP2 * 0.6;
  vec3 s = mix(c.rgb, 1.0 - c.rgb, step(th, c.rgb));
  return vec4(mix(c.rgb, s, uAmount), 1.0);
}""",
        "halftone" to """
vec4 fx(vec2 uv, vec4 c) {
  float cells = mix(120.0, 28.0, uP2);
  vec2 g = vec2(cells, cells * uRes.y / uRes.x);
  vec2 cuv = (floor(uv * g) + 0.5) / g;
  vec3 base = T(cuv).rgb;
  float r = sqrt(luma(base)) * 0.75;
  float d = length(fract(uv * g) - 0.5);
  float dotm = 1.0 - smoothstep(r - 0.12, r, d);
  vec3 ink = base * dotm + (1.0 - dotm) * vec3(0.04);
  return vec4(mix(c.rgb, ink, uAmount), 1.0);
}""",
        "crt" to """
vec4 fx(vec2 uv, vec4 c) {
  vec2 p = uv * 2.0 - 1.0;
  p *= 1.0 + dot(p, p) * 0.08 * uAmount;
  vec2 q = p * 0.5 + 0.5;
  float s = 0.0015 * uAmount;
  vec3 col = vec3(T(q + vec2(s, 0.0)).r, T(q).g, T(q - vec2(s, 0.0)).b);
  float scan = 0.85 + 0.15 * sin(q.y * uRes.y * PI * (0.5 + uP2));
  col *= mix(1.0, scan, uAmount);
  float inside = step(0.0, q.x) * step(q.x, 1.0) * step(0.0, q.y) * step(q.y, 1.0);
  col *= mix(1.0, inside, min(1.0, uAmount * 4.0));
  return vec4(col, 1.0);
}""",
        "nightVision" to """
vec4 fx(vec2 uv, vec4 c) {
  float n = hash(uv * uRes + uTime) - 0.5;
  float g = clamp(luma(c.rgb) * (1.2 + uP2 * 1.5) + n * 0.18 * uAmount, 0.0, 1.0);
  float vg = 1.0 - smoothstep(0.35, 0.8, distance(uv, vec2(0.5)));
  return vec4(mix(c.rgb, vec3(0.1, 1.0, 0.25) * g * vg, uAmount), 1.0);
}""",
        "thermal" to """
vec3 heat(float t) {
  vec3 a = mix(vec3(0.0, 0.0, 0.3), vec3(0.6, 0.0, 0.7), smoothstep(0.0, 0.25, t));
  a = mix(a, vec3(1.0, 0.2, 0.0), smoothstep(0.25, 0.5, t));
  a = mix(a, vec3(1.0, 0.9, 0.1), smoothstep(0.5, 0.8, t));
  return mix(a, vec3(1.0), smoothstep(0.8, 1.0, t));
}
vec4 fx(vec2 uv, vec4 c) { return vec4(mix(c.rgb, heat(luma(c.rgb)), uAmount), 1.0); }""",
        "emboss" to """
vec4 fx(vec2 uv, vec4 c) {
  vec2 px = (1.0 + uP2 * 2.0) / uRes;
  float e = (luma(T(uv + px).rgb) - luma(T(uv - px).rgb)) * uAmount * 3.0 + 0.5;
  return vec4(mix(c.rgb, vec3(e), clamp(uAmount * 2.0, 0.0, 1.0)), 1.0);
}""",
        "neonEdges" to """
vec4 fx(vec2 uv, vec4 c) {
  vec2 px = (1.0 + uP2 * 2.0) / uRes;
  float tl = luma(T(uv + vec2(-px.x, -px.y)).rgb);
  float t = luma(T(uv + vec2(0.0, -px.y)).rgb);
  float tr = luma(T(uv + vec2(px.x, -px.y)).rgb);
  float l = luma(T(uv + vec2(-px.x, 0.0)).rgb);
  float r = luma(T(uv + vec2(px.x, 0.0)).rgb);
  float bl = luma(T(uv + vec2(-px.x, px.y)).rgb);
  float b = luma(T(uv + vec2(0.0, px.y)).rgb);
  float br = luma(T(uv + vec2(px.x, px.y)).rgb);
  float gx = -tl - 2.0 * l - bl + tr + 2.0 * r + br;
  float gy = -tl - 2.0 * t - tr + bl + 2.0 * b + br;
  float e = clamp(length(vec2(gx, gy)) * 2.0, 0.0, 1.0);
  vec3 glow = mix(vec3(0.1, 0.9, 1.0), vec3(1.0, 0.2, 0.8), uv.x) * e;
  return vec4(mix(c.rgb, glow + c.rgb * 0.08, uAmount), 1.0);
}""",
        "crosshatch" to """
vec4 fx(vec2 uv, vec4 c) {
  float l = luma(c.rgb);
  vec2 p = uv * uRes;
  float sp = 6.0 + uP2 * 10.0;
  float h = 1.0;
  if (l < 0.8) h *= step(1.0, mod(p.x + p.y, sp));
  if (l < 0.6) h *= step(1.0, mod(p.x - p.y, sp));
  if (l < 0.4) h *= step(1.0, mod(p.x + p.y - sp * 0.5, sp));
  if (l < 0.2) h *= step(1.0, mod(p.x - p.y - sp * 0.5, sp));
  return vec4(mix(c.rgb, vec3(h), uAmount), 1.0);
}""",
        "colorSplash" to """
float hueOf(vec3 c) {
  vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
  vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
  vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
  float d = q.x - min(q.w, q.y);
  return abs(q.z + (q.w - q.y) / (6.0 * d + 1.0e-10));
}
vec4 fx(vec2 uv, vec4 c) {
  float mx = max(c.r, max(c.g, c.b));
  float mn = min(c.r, min(c.g, c.b));
  float s = (mx - mn) / (mx + 1.0e-5);
  float d = abs(hueOf(c.rgb) - uP2);
  d = min(d, 1.0 - d);
  float keep = (1.0 - smoothstep(0.06, 0.14, d)) * smoothstep(0.1, 0.3, s);
  return vec4(mix(c.rgb, mix(vec3(luma(c.rgb)), c.rgb, keep), uAmount), 1.0);
}""",
        "watercolor" to """
vec4 fx(vec2 uv, vec4 c) {
  float s = 0.003 + uP2 * 0.006;
  vec3 b = (blurTaps(uv, vec2(s, 0.0)) + blurTaps(uv, vec2(0.0, s * uRes.x / uRes.y))) * 0.5;
  vec3 w = mix(b, floor(b * 7.0 + 0.5) / 7.0, 0.6);
  return vec4(mix(c.rgb, w, uAmount), 1.0);
}""",
        "pinch" to """
vec4 fx(vec2 uv, vec4 c) {
  float asp = uRes.x / uRes.y;
  vec2 p = uv - 0.5;
  p.x *= asp;
  float rad = 0.2 + uP2 * 0.5;
  float k = 1.0 - smoothstep(0.0, rad, length(p));
  p *= 1.0 + k * uAmount * 1.5;
  p.x /= asp;
  return T(p + 0.5);
}""",
        "tile" to """
vec4 fx(vec2 uv, vec4 c) {
  if (uAmount < 0.1) return c;
  vec2 n = vec2(1.0 + floor(uAmount * 5.0 + 0.5));
  return T(fract(uv * n));
}""",
        "frostedGlass" to """
vec4 fx(vec2 uv, vec4 c) {
  vec2 n = vec2(hash(uv * uRes), hash(uv * uRes + 7.0)) - 0.5;
  return vec4(T(uv + n * uAmount * 0.03 * (0.4 + uP2)).rgb, 1.0);
}""",
        "prism" to """
vec4 fx(vec2 uv, vec4 c) {
  float a = uP2 * 2.0 * PI;
  vec2 d = vec2(cos(a), sin(a)) * uAmount * 0.06 * vec2(uRes.y / uRes.x, 1.0);
  vec3 s = (T(uv).rgb + T(uv + d).rgb + T(uv - d).rgb + T(uv + d * 2.0).rgb + T(uv - d * 2.0).rgb) / 5.0;
  return vec4(s, 1.0);
}""",
        "lightLeak" to """
vec4 fx(vec2 uv, vec4 c) {
  float t = uTime * (0.2 + uP2);
  vec2 p = vec2(0.5 + 0.6 * sin(t), 0.5 + 0.5 * cos(t * 0.7));
  float d = distance(uv, p);
  vec3 leak = mix(vec3(1.0, 0.35, 0.05), vec3(1.0, 0.8, 0.3), smoothstep(0.0, 0.6, d));
  float k = (1.0 - smoothstep(0.0, 0.7, d)) * uAmount;
  return vec4(1.0 - (1.0 - c.rgb) * (1.0 - leak * k), 1.0);
}""",
        "lensFlare" to """
vec4 fx(vec2 uv, vec4 c) {
  float asp = uRes.x / uRes.y;
  vec2 L = vec2(0.2 + 0.6 * uP2, 0.78);
  float core = 0.03 / (length((uv - L) * vec2(asp, 1.0)) + 0.03);
  vec2 axis = vec2(0.5) - L;
  vec3 f = vec3(0.0);
  for (int i = 1; i < 5; i++) {
    float fi = float(i);
    vec2 q = (uv - (L + axis * fi * 0.55)) * vec2(asp, 1.0);
    f += vec3(0.4 + 0.15 * fi, 0.5, 0.9 - 0.1 * fi) * (1.0 - smoothstep(0.0, 0.07 + 0.02 * fi, length(q))) * 0.35;
  }
  return vec4(c.rgb + (vec3(1.0, 0.85, 0.6) * core * 0.8 + f) * uAmount, 1.0);
}""",
        "rainbow" to """
vec3 hsvRgb(vec3 c) {
  vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
  vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
  return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}
vec4 fx(vec2 uv, vec4 c) {
  vec3 r = hsvRgb(vec3(fract(uv.x * 0.7 + uv.y * 0.3 + uTime * (0.1 + uP2 * 0.5)), 0.8, 1.0));
  vec3 sc = 1.0 - (1.0 - c.rgb) * (1.0 - r * 0.6);
  return vec4(mix(c.rgb, sc, uAmount), 1.0);
}""",
        "dreamy" to """
vec4 fx(vec2 uv, vec4 c) {
  float s = 0.004 + uP2 * 0.01;
  vec3 b = (blurTaps(uv, vec2(s, 0.0)) + blurTaps(uv, vec2(0.0, s * uRes.x / uRes.y))) * 0.5;
  vec3 screen = 1.0 - (1.0 - c.rgb) * (1.0 - b);
  return vec4(mix(c.rgb, mix(b, screen, 0.7), uAmount), 1.0);
}""",
        "jelly" to """
vec4 fx(vec2 uv, vec4 c) {
  float t = uTime * (2.0 + uP2 * 6.0);
  vec2 o = vec2(sin(uv.y * 8.0 + t), cos(uv.x * 8.0 + t * 1.3)) * uAmount * 0.012;
  return T(uv + o);
}""",
        "spinZoom" to """
vec4 fx(vec2 uv, vec4 c) {
  float w = uTime * (1.0 + uP2 * 3.0);
  float a = sin(w) * uAmount * 0.35;
  float z = 1.0 + uAmount * 0.2 * (1.0 + sin(w * 2.0));
  float asp = uRes.x / uRes.y;
  vec2 p = uv - 0.5;
  p.x *= asp;
  p = rot(p, a) / z;
  p.x /= asp;
  return T(p + 0.5);
}""",
        // Stateful: drawn by TrailFx, which passes the trail so far as uPrev. uKeep is how much of it stays
        // this frame (0 on the first frame after a seek: no trail); uReplay 1 repeats the last frame as is.
        "trail" to """
uniform sampler2D uPrev;
uniform float uKeep;
uniform float uReplay;
vec4 fx(vec2 uv, vec4 c) {
  vec3 p = texture2D(uPrev, uv).rgb;
  // Each frame the trail moves at least one 8-bit level closer to the picture, so faint ghosts can't get
  // stuck where rounding would keep them (10/255 * 0.95 rounds back to 10/255).
  vec3 d = (p - c.rgb) * uKeep;
  vec3 soft = c.rgb + sign(d) * max(abs(d) - 1.0 / 255.0, 0.0);
  vec3 bright = max(c.rgb, p * uKeep - 1.0 / 255.0);
  vec3 o = mix(soft, bright, uP2);
  return vec4(mix(o, p, uReplay), 1.0);
}""",
    )

    /** Shaders used by the engine itself (not offered as effects): animated opacity. */
    val INTERNAL: Map<String, String> = mapOf(
        "opacity" to """
vec4 fx(vec2 uv, vec4 c) { return vec4(c.rgb * uAmount, 1.0); }""",
    )

    private const val PARAM_PRELUDE = """
precision highp float;
varying vec2 vTexSamplingCoord;
uniform sampler2D uTexSampler;
uniform vec4 uA;
uniform vec4 uB;
uniform float uTime;
uniform vec2 uRes;
const float PI = 3.14159265;
float luma(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }
vec2 rot(vec2 p, float a) { float s = sin(a), k = cos(a); return vec2(k * p.x - s * p.y, s * p.x + k * p.y); }
"""

    /** Keeps every uniform alive, like [MAIN], then writes the shader's colour and alpha. */
    private const val PARAM_MAIN = """
void main() {
  vec2 uv = vTexSamplingCoord;
  vec4 c = texture2D(uTexSampler, uv);
  vec4 o = fx(uv, c);
  float keep = step(1.0e9, uA.x + uB.x + uTime + uRes.x + uRes.y);
  gl_FragColor = vec4(clamp(o.rgb, 0.0, 1.0), clamp(o.a, 0.0, 1.0) + keep);
}
"""

    /** uA = exposure, contrast, saturation, warmth; uB = gate (0 = untouched), vignette. */
    const val ADJUST = """
vec4 fx(vec2 uv, vec4 c) {
  vec3 rgb = c.rgb * exp2(uA.x);
  rgb = (rgb - 0.5) * (1.0 + uA.y) + 0.5;
  float l = luma(rgb);
  rgb = mix(vec3(l), rgb, 1.0 + uA.z);
  rgb += vec3(uA.w * 0.07, uA.w * 0.01, -uA.w * 0.07);
  float d = distance(uv, vec2(0.5));
  rgb *= 1.0 - uB.y * smoothstep(0.28, 0.85, d);
  return vec4(mix(c.rgb, rgb, uB.x), c.a);
}
"""

    /** uA = key rgb + similarity, uB = smoothness, spill, premultiply flag. */
    const val CHROMA_KEY = """
vec2 cbcr(vec3 c) { return vec2(-0.169 * c.r - 0.331 * c.g + 0.5 * c.b, 0.5 * c.r - 0.419 * c.g - 0.081 * c.b); }
vec4 fx(vec2 uv, vec4 c) {
  float d = distance(cbcr(c.rgb), cbcr(uA.rgb));
  float sim = uA.a * 0.35;
  float soft = max(uB.x * 0.3, 0.002);
  float a = smoothstep(sim, sim + soft, d);
  // Spill: pull remaining key tint out of the edge pixels.
  float near = clamp(1.0 - d / (sim + soft + 0.12), 0.0, 1.0) * uB.y;
  vec3 rgb = mix(c.rgb, vec3(luma(c.rgb)), near);
  // uB.z = 1 writes premultiplied colour (main track: the cut-out area goes black); 0 keeps straight colour for the overlay compositor.
  return vec4(uB.z > 0.5 ? rgb * a : rgb, a);
}"""

    /**
     * uA = centre x, y, width, height; uB = rotation (radians), feather, flags (1 = invert, 2 = premultiply), shape*10 + strength.
     * Distances are in frame-height units so a circle stays round.
     */
    const val MASK = """
float sdBox(vec2 p, vec2 h) { vec2 q = abs(p) - h; return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0); }
vec4 fx(vec2 uv, vec4 c) {
  float ax = uRes.x / uRes.y;
  vec2 p = rot((uv - uA.xy) * vec2(ax, 1.0), -uB.x);
  vec2 ext = uA.zw * 0.5 * vec2(ax, 1.0);
  float shape = floor(uB.w / 10.0 + 0.5);
  float strength = uB.w - shape * 10.0;
  float d;
  if (shape < 0.5) d = sdBox(p, ext);
  else if (shape < 1.5) d = (length(p / ext) - 1.0) * min(ext.x, ext.y);
  else if (shape < 2.5) d = p.y;
  else d = abs(p.y) - ext.y;
  float f = max(uB.y * 0.25, 0.0015);
  float m = 1.0 - smoothstep(-f, f, d);
  float flags = uB.z;
  bool premult = flags > 1.5;
  if (mod(flags, 2.0) > 0.5) m = 1.0 - m;
  m = mix(1.0, m, clamp(strength, 0.0, 1.0));
  return vec4(premult ? c.rgb * m : c.rgb, c.a * m);
}"""

    /**
     * uA = hue centre, hue half-width (turns), softness, saturation floor; uB = hue shift (turns), saturation gain,
     * luminance gain. Only pixels near the chosen hue (and not grey) are changed.
     */
    const val QUALIFIER = """
vec3 rgb2hsv(vec3 c) {
  vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
  vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
  vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
  float d = q.x - min(q.w, q.y);
  float e = 1.0e-10;
  return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}
vec3 hsv2rgb(vec3 c) {
  vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
  vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
  return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}
vec4 fx(vec2 uv, vec4 c) {
  vec3 hsv = rgb2hsv(c.rgb);
  float d = abs(hsv.x - uA.x);
  d = min(d, 1.0 - d);
  float w = max(uA.y, 0.001);
  float m = 1.0 - smoothstep(w * (1.0 - uA.z), w, d);
  m *= smoothstep(uA.w * 0.6, uA.w + 0.04, hsv.y);
  hsv.x = fract(hsv.x + uB.x * m + 1.0);
  hsv.y = clamp(hsv.y * mix(1.0, uB.y, m), 0.0, 1.0);
  hsv.z = clamp(hsv.z * (1.0 + uB.z * m), 0.0, 1.0);
  return vec4(hsv2rgb(hsv), c.a);
}"""

    /**
     * Adjust (exposure/warmth gains, contrast, saturation) for animated values. Matches Media3's
     * RgbAdjustment, Contrast and HslAdjustment as used by PikoVisuals.color: gains then clamp,
     * contrast around mid-grey, then saturation added in HSL.
     */
    const val COLOR_ADJUST = """
vec3 rgb2hsl(vec3 c) {
  float mx = max(max(c.r, c.g), c.b);
  float mn = min(min(c.r, c.g), c.b);
  float l = (mx + mn) * 0.5;
  float d = mx - mn;
  if (d < 1.0e-6) return vec3(0.0, 0.0, l);
  float s = l > 0.5 ? d / (2.0 - mx - mn) : d / (mx + mn);
  float h;
  if (mx == c.r) h = (c.g - c.b) / d + (c.g < c.b ? 6.0 : 0.0);
  else if (mx == c.g) h = (c.b - c.r) / d + 2.0;
  else h = (c.r - c.g) / d + 4.0;
  return vec3(h / 6.0, s, l);
}
float hue2rgb(float p, float q, float t) {
  t = fract(t);
  if (t < 1.0 / 6.0) return p + (q - p) * 6.0 * t;
  if (t < 0.5) return q;
  if (t < 2.0 / 3.0) return p + (q - p) * (2.0 / 3.0 - t) * 6.0;
  return p;
}
vec3 hsl2rgb(vec3 hsl) {
  if (hsl.y <= 0.0) return vec3(hsl.z);
  float q = hsl.z < 0.5 ? hsl.z * (1.0 + hsl.y) : hsl.z + hsl.y - hsl.z * hsl.y;
  float p = 2.0 * hsl.z - q;
  return vec3(hue2rgb(p, q, hsl.x + 1.0 / 3.0), hue2rgb(p, q, hsl.x), hue2rgb(p, q, hsl.x - 1.0 / 3.0));
}
vec4 fx(vec2 uv, vec4 c) {
  vec3 rgb = clamp(c.rgb * uA.xyz, 0.0, 1.0);
  rgb = clamp(uA.w * (rgb - 0.5) + 0.5, 0.0, 1.0);
  if (uB.x != 0.0) {
    vec3 hsl = rgb2hsl(rgb);
    hsl.y = clamp(hsl.y + uB.x, 0.0, 1.0);
    rgb = hsl2rgb(hsl);
  }
  return vec4(rgb, c.a);
}"""

    fun paramFragment(body: String): String = PARAM_PRELUDE + body + PARAM_MAIN

    fun fragment(id: String): String {
        val body = requireNotNull(DEFS[id] ?: INTERNAL[id]) { "Unknown effect: $id" }
        return PRELUDE + BLUR9 + body + MAIN
    }
}
