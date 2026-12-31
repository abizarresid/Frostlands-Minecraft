// Mist where a tall fall lands (final). composite3 leaves a note in colortex6 at the foot of each falling sheet of two
// blocks or more: r how much, g its distance/128, b the height it lands at (from the eye, /64 + 0.5), a how lit it is/4,
// each times r, so that any blurred mip level still gives them back. Here the mip levels spread it into the air round the
// foot: a soft drifting cloud a couple of blocks high, hidden behind whatever stands in front of the fall.
// Needs: uniforms.glsl, common.glsl; depthtex0.
const bool colortex6MipmapEnabled = true;
uniform sampler2D colortex6;
uniform sampler2D colortex1;   // a > 0.5: the top of water (for the rings)

vec4 mistTap(vec2 s, float lod) {
    vec2 e = smoothstep(vec2(-0.03), vec2(0.03), s) * smoothstep(vec2(-0.03), vec2(0.03), 1.0 - s);
    // (colortex6 is a quarter of the screen's size: its level 0 is level 2 of the screen)
    return textureLod(colortex6, clamp(s, 0.001, 0.999), max(lod - 2.0 + log2(viewHeight / 1440.0), 0.0)) * (e.x * e.y);
}

vec3 fallMist(vec3 color, vec2 uv) {
    // which way world-up points on screen here (in uv, one unit being the height of the screen)
    vec3 upV = mat3(gbufferModelView) * vec3(0.0, 1.0, 0.0);
    vec4 c = gbufferProjection * vec4(upV, 0.0);
    vec2 aspect = vec2(viewWidth / viewHeight, 1.0);
    vec2 d = 0.5 * (c.xy - (uv * 2.0 - 1.0) * c.w) * aspect;
    vec2 upS = length(d) > 1e-4 ? normalize(d) : vec2(0.0, 1.0);
    vec2 U = upS / aspect, R = vec2(upS.y, -upS.x) / aspect;

    // anything near this pixel, or under it? (two coarse taps; almost everywhere the answer is no)
    vec4 s = mistTap(uv - U * 0.02, 7.0) + mistTap(uv - U * 0.11, 7.5);
    if (s.r < 0.0006) return color;
    float dist = max(s.g / s.r * 128.0, 1.0);
    float grow = 1.0 + 0.6 * smoothstep(25.0, 70.0, dist);                 // a bigger cloud far off, so it still reads
    float k = clamp(gbufferProjection[1][1] * 0.5 * grow / dist, 0.004, 0.22);   // one block at the fall, on screen
    float lod = clamp(log2(k * 1440.0 * 0.9), 3.0, 8.0);
    vec4 h = mistTap(uv - U * (k * 0.30), lod) * 0.24
           + mistTap(uv - U * (k * 0.45) - R * (k * 1.35), lod) * 0.14
           + mistTap(uv - U * (k * 0.45) + R * (k * 1.35), lod) * 0.14
           + mistTap(uv - U * (k * 1.55), lod) * 0.20
           + mistTap(uv + U * (k * 0.35), lod) * 0.10
           + mistTap(uv - U * (k * 2.70) - R * (k * 0.80), lod) * 0.09
           + mistTap(uv - U * (k * 2.70) + R * (k * 0.80), lod) * 0.09;
    if (h.r < 0.0004) return color;
    dist = h.g / h.r * 128.0;
    float yFoot = (h.b / h.r - 0.5) * 64.0;
    float lit = h.a / h.r * 4.0;

    float depth = texture(depthtex0, uv).r;
    if (depth < 0.56) return color;                                   // the hand
    vec3 view = screenToView(uv, min(depth, 0.99999));
    float scene = depth >= 1.0 ? 1e4 : length(view);
    vec3 ray = mat3(gbufferModelViewInverse) * normalize(view);
    vec3 p = ray * dist;                                              // where the mist would be along this line of sight
    float high = p.y - yFoot;
    float t = frameTimeCounter;

    // on the water round the foot: a ragged apron of foam, and rings running out. How much of the blurred note lies
    // around this spot says how near the foot is, so the foam and the rings follow its outline. (Seen at a low angle the
    // water toward you is squashed on screen: the taps up the screen reach less far.)
    if (depth < 1.0 && abs(ray.y * scene - yFoot) < 0.45 && scene > dist - 3.5 && textureLod(colortex1, uv, 0.0).a > 0.5) {
        float flat_ = clamp(-ray.y * 1.6, 0.18, 1.0);
        float near_ = (mistTap(uv, lod - 0.6).r * 0.30
                     + mistTap(uv + U * (k * 0.70 * flat_), lod - 0.6).r * 0.25
                     + mistTap(uv + U * (k * 1.60 * flat_), lod - 0.3).r * 0.17
                     + mistTap(uv - R * (k * 0.90), lod - 0.3).r * 0.14
                     + mistTap(uv + R * (k * 0.90), lod - 0.3).r * 0.14);
        vec3 wq = ray * scene + cameraPosition;
        float churn = valueNoise(wq.xz * 2.3 + vec2(t * 0.8, -t * 0.55)) * 0.6 + valueNoise(wq.xz * 5.6 - vec2(t * 1.4, t * 1.0)) * 0.4;
        float ring = sin(log(near_ + 1e-4) * 10.0 + t * 6.0 + valueNoise(wq.xz * 1.3) * 2.2);
        float ringAt = smoothstep(0.003, 0.03, near_) * (1.0 - smoothstep(0.10, 0.30, near_));
        color *= 1.0 + 0.20 * ring * ringAt;
        color = mix(color, vec3(0.80, 0.87, 0.93) * lit, smoothstep(0.45, 1.0, ring) * ringAt * 0.20);   // (shows on dark water too)
        float foam = smoothstep(0.22, 0.62, near_ * 2.6 * (0.25 + 1.5 * churn));
        color = mix(color, vec3(0.80, 0.87, 0.93) * lit, foam * 0.80);
    }

    vec3 q = ray * min(dist, scene) + cameraPosition;
    float n = valueNoise3D(q * vec3(1.1, 0.8, 1.1) + vec3(t * 0.20, -t * 0.55, t * 0.12)) * 0.65
            + valueNoise3D(q * 2.6 + vec3(-t * 0.25, -t * 1.10, 0.0)) * 0.35;
    float gk = groveK();                                             // Golden Grove: more spray, warm in the low sun
    float amt = (1.0 - exp(-h.r * 9.0)) * (1.0 + 0.6 * gk)
              * smoothstep(-0.9, 0.2, high) * (1.0 - smoothstep(0.7, (3.6 + 1.8 * n) * grow * (1.0 + 0.45 * gk), high))   // a low, ragged top
              * smoothstep(dist - 3.4, dist - 0.4, scene)             // nothing over what stands in front of the fall
              * smoothstep(1.0, 4.0, dist)                            // and it thins away as you walk into it
              * (0.42 + 0.80 * smoothstep(0.28, 0.78, n));
    return mix(color, mix(vec3(0.84, 0.90, 0.97), vec3(1.12, 0.96, 0.74), gk) * lit, clamp(amt, 0.0, mix(0.80, 0.55, gk)));
}
