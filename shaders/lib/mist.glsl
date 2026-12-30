// Mist where a tall fall lands (final). composite leaves a note in colortex6 at the foot of each falling sheet of two
// blocks or more: r how much, g its distance/64, b the height it lands at (from the eye, /64 + 0.5), a how lit it is/4,
// each times r, so that any blurred mip level still gives them back. Here the mip levels spread it into the air round the
// foot: a soft drifting cloud a couple of blocks high, hidden behind whatever stands in front of the fall.
// Needs: uniforms.glsl, common.glsl; depthtex0.
const bool colortex6MipmapEnabled = true;
uniform sampler2D colortex6;
uniform sampler2D colortex1;   // a > 0.5: the top of water (for the rings)

vec4 mistTap(vec2 s, float lod) {
    vec2 e = smoothstep(vec2(-0.03), vec2(0.03), s) * smoothstep(vec2(-0.03), vec2(0.03), 1.0 - s);
    return textureLod(colortex6, clamp(s, 0.001, 0.999), max(lod + log2(viewHeight / 1440.0), 0.0)) * (e.x * e.y);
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
    float dist = max(s.g / s.r * 64.0, 1.0);
    float k = clamp(gbufferProjection[1][1] * 0.5 / dist, 0.004, 0.22);   // one block at the fall, on screen
    float lod = clamp(log2(k * 1440.0 * 0.9), 3.0, 8.0);
    vec4 h = mistTap(uv - U * (k * 0.30), lod) * 0.24
           + mistTap(uv - U * (k * 0.35) - R * (k * 0.95), lod) * 0.14
           + mistTap(uv - U * (k * 0.35) + R * (k * 0.95), lod) * 0.14
           + mistTap(uv - U * (k * 1.20), lod) * 0.20
           + mistTap(uv + U * (k * 0.35), lod) * 0.10
           + mistTap(uv - U * (k * 2.05) - R * (k * 0.60), lod) * 0.09
           + mistTap(uv - U * (k * 2.05) + R * (k * 0.60), lod) * 0.09;
    if (h.r < 0.0004) return color;
    dist = h.g / h.r * 64.0;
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

    // rings running out over the water from the foot: the blurred note falls off with distance from it, so lines of
    // equal strength circle the foot
    if (depth < 1.0 && abs(ray.y * scene - yFoot) < 0.6 && textureLod(colortex1, uv, 0.0).a > 0.5) {
        vec3 wq = ray * scene + cameraPosition;
        float ring = sin(log(h.r) * 11.0 + t * 5.0 + valueNoise(wq.xz * 1.3) * 2.0);
        color *= 1.0 + 0.11 * ring * smoothstep(0.002, 0.02, h.r) * (1.0 - smoothstep(0.08, 0.25, h.r));
    }

    vec3 q = ray * min(dist, scene) + cameraPosition;
    float n = valueNoise3D(q * vec3(1.1, 0.8, 1.1) + vec3(t * 0.20, -t * 0.55, t * 0.12)) * 0.65
            + valueNoise3D(q * 2.6 + vec3(-t * 0.25, -t * 1.10, 0.0)) * 0.35;
    float amt = (1.0 - exp(-h.r * 6.0))
              * smoothstep(-0.9, 0.2, high) * (1.0 - smoothstep(0.5, 2.6 + 1.2 * n, high))   // a low, ragged top
              * smoothstep(dist - 2.2, dist - 0.2, scene)             // nothing over what stands in front of the fall
              * smoothstep(1.0, 4.0, dist)                            // and it thins away as you walk into it
              * (0.20 + 1.15 * smoothstep(0.28, 0.78, n));
    return mix(color, vec3(0.84, 0.90, 0.97) * lit, clamp(amt, 0.0, 0.72));
}
