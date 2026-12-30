package app.piko.piko

import kotlin.math.abs

/**
 * Transitions drawn by a GPU pass on each lane, instead of only opacity and movement:
 * mask wipes (wipe, iris, clock, blinds) and effects that peak mid-join (blur, RGB split, ripple,
 * swirl, light leak). Each lane runs the same pass; the compositor still stacks the two lanes.
 */
object TransitionShaders {
    val CODES = mapOf("wipe" to 1, "iris" to 2, "clockWipe" to 3, "blinds" to 4,
        "blur" to 5, "rgbSplit" to 6, "ripple" to 7, "swirl" to 8, "lightLeak" to 9)
    /** Kinds whose top lane is cut by a mask instead of faded. */
    val MASKED = setOf("wipe", "iris", "clockWipe", "blinds")

    val NEUTRAL = FloatArray(8)

    private fun vector(dir: String): Pair<Float, Float> = when (dir) {
        "left" -> -1f to 0f
        "right" -> 1f to 0f
        "up" -> 0f to 1f
        "down" -> 0f to -1f
        else -> throw IllegalArgumentException("Invalid transition direction.")
    }

    /** Peaks at the middle of the join: 0 at both ends, 1 in the middle. */
    fun peak(p: Float): Float = 1f - abs(2f * p.coerceIn(0f, 1f) - 1f)

    /**
     * Uniforms for one lane. uA = kind code, progress, incoming (1/0), top lane (1/0);
     * uB = direction x, direction y, intensity, unused.
     */
    fun params(kind: String, dir: String, incoming: Boolean, top: Boolean, p: Float, intensity: Float): FloatArray {
        val code = requireNotNull(CODES[kind]) { "Not a shader transition." }
        require(intensity.isFinite() && intensity in 0f..1f) { "Invalid transition intensity." }
        val (vx, vy) = vector(dir)
        return floatArrayOf(code.toFloat(), p.coerceIn(0f, 1f), if (incoming) 1f else 0f, if (top) 1f else 0f, vx, vy, intensity, 0f)
    }

    /** Fragment body for [ParamFx]. Code 0 leaves the frame untouched. */
    const val BODY = """
vec4 texAt(vec2 p) { return texture2D(uTexSampler, clamp(p, 0.0, 1.0)); }

float coverage(vec2 uv, float code, float p, vec2 dir) {
  float aspect = uRes.x / uRes.y;
  float soft = 0.05;
  float pp = p * (1.0 + 2.0 * soft) - soft;
  if (code < 1.5) {
    float q = dot(uv - 0.5, dir) + 0.5;
    return 1.0 - smoothstep(pp - soft, pp + soft, q);
  } else if (code < 2.5) {
    float r = length((uv - 0.5) * vec2(aspect, 1.0));
    float rmax = length(vec2(aspect, 1.0) * 0.5);
    return 1.0 - smoothstep(rmax * pp - soft, rmax * pp + soft, r);
  } else if (code < 3.5) {
    vec2 v = uv - 0.5;
    float a = fract(atan(v.x, v.y) / (2.0 * PI));
    return 1.0 - smoothstep(pp - soft * 0.5, pp + soft * 0.5, a);
  } else {
    float q = dot(uv - 0.5, dir) + 0.5;
    float s = fract(q * 8.0);
    return 1.0 - smoothstep(pp - soft, pp + soft, s);
  }
}

vec4 fx(vec2 uv, vec4 c) {
  float code = uA.x;
  if (code < 0.5) return c;
  float p = uA.y;
  float incoming = uA.z;
  float top = uA.w;
  vec2 dir = uB.xy;
  float k = uB.z;
  float e = 1.0 - abs(2.0 * p - 1.0);
  float aspect = uRes.x / uRes.y;
  if (code < 4.5) {
    float cover = coverage(uv, code, p, dir);
    float m = top > 0.5 ? (incoming > 0.5 ? cover : 1.0 - cover) : 1.0;
    return vec4(c.rgb * m, c.a * m);
  }
  if (code < 5.5) {
    float radius = e * k * 0.06;
    vec4 sum = vec4(0.0);
    for (int i = 0; i < 18; i++) {
      float f = float(i);
      float ang = f * 2.39996;
      float rr = sqrt((f + 0.5) / 18.0) * radius;
      sum += texAt(uv + vec2(cos(ang) / aspect, sin(ang)) * rr);
    }
    return sum / 18.0;
  }
  if (code < 6.5) {
    float band = floor(uv.y * 28.0);
    float jitter = sin(band * 12.9898 + floor(p * 14.0) * 4.1) * 0.5 + 0.5;
    float off = e * k * (0.035 + 0.03 * jitter);
    float r = texAt(uv + vec2(off, 0.0)).r;
    float g = texAt(uv).g;
    float b = texAt(uv - vec2(off, 0.0)).b;
    return vec4(r, g, b, c.a);
  }
  if (code < 7.5) {
    vec2 v = (uv - 0.5) * vec2(aspect, 1.0);
    float d = length(v);
    float wave = sin(d * 34.0 - p * 22.0) * e * k * 0.035;
    vec2 n = d > 0.0001 ? v / d : vec2(0.0);
    return texAt(uv + vec2(n.x / aspect, n.y) * wave);
  }
  if (code < 8.5) {
    vec2 v = (uv - 0.5) * vec2(aspect, 1.0);
    float d = length(v);
    float ang = e * k * 3.2 * (1.0 - smoothstep(0.0, 0.75, d));
    vec2 w = rot(v, ang);
    return texAt(vec2(w.x / aspect, w.y) + 0.5);
  }
  vec2 centre = vec2(mix(-0.25, 1.25, p), 0.5 + 0.22 * sin(p * 5.0));
  float glow = pow(clamp(1.0 - distance((uv - centre) * vec2(aspect, 1.0), vec2(0.0)) * 1.3, 0.0, 1.0), 2.0);
  float streak = pow(clamp(1.0 - abs(uv.y - centre.y) * 2.4, 0.0, 1.0), 3.0) * clamp(1.0 - abs(uv.x - centre.x) * 1.1, 0.0, 1.0);
  vec3 leak = vec3(1.0, 0.52, 0.18) * glow + vec3(1.0, 0.82, 0.45) * streak * 0.7;
  vec3 amount = leak * e * k * 1.25;
  return vec4(1.0 - (1.0 - c.rgb) * (1.0 - clamp(amount, 0.0, 1.0)), c.a);
}"""
}
