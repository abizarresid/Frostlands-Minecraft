// Heat and light in the air around lava and fire (composite). Terrain notes in colortex2 where it is hot: b = how hot,
// g = its distance/64 times b, so any blurred mip level still gives the distance back (g / b * 64). Nothing here looks
// at a place: only at that buffer, depth, and whether you are under ground.
// Needs: uniforms.glsl, common.glsl; colortex2 with mipmaps, depthtex0.

// 1 under ground (and in dimensions without a sky), 0 out in the open, by day or night
float airUnder() {
#ifdef END
    return 0.0;
#else
    return 1.0 - smoothstep(16.0, 96.0, float(eyeBrightnessSmooth.y));
#endif
}

// which way world-up points on screen at this spot: xy = unit step (aspect corrected), z = 0 looking straight up or
// down to 1 looking level, w = how far down the screen one can go before passing the point straight below
vec4 screenUp(vec2 uv) {
    vec3 up = mat3(gbufferModelView) * vec3(0.0, 1.0, 0.0);
    vec4 c = gbufferProjection * vec4(up, 0.0);
    vec2 aspect = vec2(viewWidth / viewHeight, 1.0);
    vec2 d = 0.5 * (c.xy - (uv * 2.0 - 1.0) * c.w);
    float len = length(d * aspect);
    vec2 dir = len > 1e-4 ? d / len : vec2(0.0, 1.0);
    float room = c.w < -1e-4 ? length((uv - (0.5 * c.xy / c.w + 0.5)) * aspect) : 1.0;
    return vec4(dir, smoothstep(0.12, 0.40, length(up.xy)), room);
}

float heatDistance(vec4 h) { return clamp(h.g / max(h.b, 1e-4) * 64.0, 0.5, 64.0); }

float sceneDistance(vec2 uv, float depth) { return depth >= 1.0 ? 1e4 : length(screenToView(uv, depth)); }

// mip level counted for a 1440-pixel-high picture, so the blur is the same size on any screen
float heatLod(float l) { return max(l + log2(viewHeight / 1440.0), 0.0); }

// blurred heat from further down the screen, fading out past the screen's edge instead of smearing the last row
vec4 heatAt(vec2 s, float lod) {
    vec2 e = smoothstep(vec2(-0.02), vec2(0.04), s) * smoothstep(vec2(-0.02), vec2(0.04), 1.0 - s);
    return textureLod(colortex2, clamp(s, 0.001, 0.999), heatLod(lod)) * (e.x * e.y);
}

#ifdef HEAT_SHIMMER
// Hot air bends the picture a little, above and on lava and fire. Never the hand, nothing that stands in front of the
// heat, and never a pixel pulled from something nearer. Returns where to read the scene from.
vec2 heatShimmer(vec2 uv, vec2 baseUV, float depth0, float dist, vec3 ray, vec4 up) {
    if (depth0 < 0.56) return baseUV;
    // anything hot near this pixel or a little below it? (one tap; almost everywhere the answer is no)
    if (textureLod(colortex2, uv - up.xy * 0.025, heatLod(6.0)).b < 0.001) return baseUV;
    vec4 h = textureLod(colortex2, uv, heatLod(2.0)) * 0.70
           + textureLod(colortex2, uv - up.xy * 0.020, heatLod(3.0))
           + textureLod(colortex2, uv - up.xy * 0.052, heatLod(4.5)) * 0.55;
    if (h.b < 0.004) return baseUV;
    float hd = heatDistance(h);
    float strength = clamp(h.b * 1.8, 0.0, 1.0) * (1.0 - smoothstep(20.0, 44.0, hd)) * smoothstep(hd - 1.6, hd - 0.2, dist);
    // whole seas of lava: gentler
    strength *= mix(1.0, 0.65, smoothstep(0.12, 0.55, heatAt(uv - up.xy * (0.11 * up.z), 8.0).b));
    if (strength < 0.003) return baseUV;

    vec2 aspect = vec2(viewWidth / viewHeight, 1.0);
    vec2 upSq = up.xy * aspect;
    upSq /= max(length(upSq), 1e-4);
    vec2 rightSq = vec2(upSq.y, -upSq.x);
    // waves of hot air rising, fixed to the world's directions so they don't ride along as you turn
    vec3 np = ray * vec3(32.0, 30.0, 32.0);
    float t = frameTimeCounter * 3.6;
    vec2 wob = vec2(valueNoise3D(np - vec3(0.0, t, 0.0)) - 0.5,
                    valueNoise3D(np * 1.2 + 17.3 - vec3(0.0, t * 1.15, 0.0)) - 0.5) * 2.0;
    vec2 suv = clamp(baseUV + (wob.x * rightSq + wob.y * upSq * 0.6) / aspect * 0.0065 * strength, 0.0005, 0.9995);
    float sd = texture(depthtex0, suv).r;
    if (sd < 0.56 || sceneDistance(suv, sd) < min(hd, dist) - 1.2) return baseUV;
    // and never lift bright lava onto what isn't lava
    if (textureLod(colortex2, suv, 0.0).b > 0.04 && textureLod(colortex2, uv, 0.0).b <= 0.04) return baseUV;
    return suv;
}
#endif

#ifdef LAVA_AIR
// Lava and fire warm what is near them (a soft wash taken from the heat on screen), breathing slowly.
vec3 heatWarmth(vec3 color, vec2 uv, float dist, vec3 ray, float under) {
    vec4 a = textureLod(colortex2, uv, heatLod(5.0));
    vec4 b = textureLod(colortex2, uv, heatLod(7.5));
    vec4 h = a * 0.40 + b * 0.35 + textureLod(colortex2, uv, heatLod(9.0)) * 0.25;
    if (h.b < 0.002) return color;
    float own = 1.0 - smoothstep(0.02, 0.20, textureLod(colortex2, uv, 0.0).b);   // not the lava and flames themselves
    float nearBy = 1.0 - smoothstep(5.0, 18.0, abs(dist - heatDistance(a.b > 0.004 ? a : h)));
    float breathe = 0.90 + 0.16 * sin(frameTimeCounter * 1.35 + ray.x * 2.0 + ray.z * 2.0);
    float amt = smoothstep(0.002, 0.03, h.b) * clamp(h.b / (h.b + 0.12) * 1.4, 0.0, 1.0) * nearBy * own * breathe * under;
    return color * (vec3(1.0) + vec3(0.95, 0.26, -0.12) * amt) + vec3(0.010, 0.0028, 0.0004) * amt;
}

// A thin warm haze above and beyond lava in big spaces: more the further the surface behind it, none in front of the
// lava or close by, so ledges and figures in the foreground stay cut out sharp.
vec3 heatHaze(vec3 color, vec2 uv, float dist, vec3 ray, vec4 up, float under) {
    vec4 h = heatAt(uv - up.xy * (0.055 * up.z), 6.0) * 0.6 + heatAt(uv - up.xy * (0.13 * up.z), 8.0) * 0.4;
    if (h.b < 0.002) return color;
    float hd = heatDistance(h);
    float depth = 1.0 - exp(-max(dist - 7.0, 0.0) * 0.032);
    float behind = smoothstep(hd - 1.0, hd + 6.0, dist);
    float wisp = 0.65 + 0.70 * valueNoise3D(ray * 5.5 - vec3(0.0, frameTimeCounter * 0.14, 0.0));
    float a = h.b / (h.b + 0.20) * depth * behind * wisp * under * 0.22;
    return color * (1.0 - a * 0.4) + vec3(0.22, 0.055, 0.012) * a;
}

// Soft light rising over lava: a few steps down the screen (along world-down), gathering heat. Anything nearer than the
// lava on the way (a chain, a pillar, an arch) cuts the shaft off above itself.
vec3 heatShafts(vec2 uv, float dist, vec3 ray, vec4 up, float under) {
    float maxLen = min(0.26 * up.z, up.w - 0.02);
    if (maxLen < 0.01) return vec3(0.0);
    float below = heatAt(uv - up.xy * min(0.06, maxLen), 6.0).b + heatAt(uv - up.xy * min(0.17, maxLen), 7.0).b;
    if (below < 0.003) return vec3(0.0);
    float self = textureLod(colortex2, uv, 0.0).b;
    if (self > 0.2) return vec3(0.0);
    const int STEPS = 7;
    float jitter = ign(gl_FragCoord.xy);
    float wall = dist, acc = 0.0, dsum = 0.0;
    for (int i = 0; i < STEPS; i++) {
        float f = (float(i) + jitter) / float(STEPS);
        vec2 s = uv - up.xy * (0.012 + f * maxLen);
        vec2 edge = smoothstep(vec2(0.0), vec2(0.07), s) * smoothstep(vec2(0.0), vec2(0.07), 1.0 - s);
        if (edge.x * edge.y <= 0.001) break;
        vec4 h = textureLod(colortex2, s, heatLod(2.5));
        if (h.b > 0.012) {
            float src = heatDistance(h);
            float c = h.b * smoothstep(src - 0.5, src + 1.5, wall) * (1.0 - f) * sqrt(1.0 - f) * edge.x * edge.y;
            acc += c;
            dsum += src * c;
        } else {
            float d = texture(depthtex0, s).r;
            if (d >= 0.56) wall = min(wall, sceneDistance(s, d));
        }
    }
    if (acc <= 0.0005) return vec3(0.0);
    // the shafts waver, fixed in the world so they stay put as you turn
    vec3 hit = mod(cameraPosition, 512.0) + ray * (dsum / acc);
    float wisp = valueNoise(vec2(dot(hit.xz, vec2(0.62, 0.55)), hit.y * 0.16 - frameTimeCounter * 0.30));
    float k = acc / float(STEPS) * 0.60 * (0.25 + 1.5 * wisp) * up.z * under * (1.0 - self * 4.0);
    k *= 1.0 - 0.5 * smoothstep(0.18, 0.65, below * 0.5);
#ifdef NETHER
    k *= 0.4;   // a whole sea below: keep its columns faint
#endif
    return vec3(1.0, 0.30, 0.045) * max(k, 0.0) / (1.0 + max(k, 0.0) * 2.0);
}
#endif

#ifdef EMBERS
vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}

// A few sparks drifting up, in the world (cells that rise; a short walk through those around the heat's distance), only
// where there is lava or fire below on screen.
vec3 heatEmbers(vec2 uv, float dist, vec3 ray, vec4 up, float under) {
    vec4 h = heatAt(uv - up.xy * (0.07 * up.z), 7.0) * 0.6 + heatAt(uv - up.xy * (0.18 * up.z), 8.0) * 0.4;
    if (h.b < 0.003) return vec3(0.0);
    float hd = heatDistance(h);
    float t0 = max(1.5, hd - 5.0), t1 = min(dist - 0.35, hd + 4.0);
    if (t0 >= t1) return vec3(0.0);

    const float CELL = 2.2;
    float t = frameTimeCounter;
    float rise = t * 0.8;
    float riseCell = floor(rise / CELL);
    vec3 camCell = floor(cameraPosition / CELL);
    vec3 camFrac = cameraPosition - camCell * CELL - vec3(0.0, rise - riseCell * CELL, 0.0);
    vec3 base = camCell - vec3(0.0, riseCell, 0.0);

    vec3 dir = mix(ray, vec3(1e-4), lessThan(abs(ray), vec3(1e-4)));
    vec3 p = (camFrac + dir * t0) / CELL;
    vec3 cell = floor(p);
    vec3 stp = sign(dir);
    vec3 tDelta = CELL / abs(dir);
    vec3 tMax = (cell + max(stp, 0.0) - p) * CELL / dir + t0;
    float pxWorld = 2.0 / (gbufferProjection[1][1] * viewHeight);   // blocks per pixel, per block of distance

    vec3 light = vec3(0.0);
    for (int i = 0; i < 9; i++) {
        vec3 id = mod(cell + base, 512.0);
        if (hash13(id + 7.13) < 0.42) {
            vec3 r = hash33(id + 31.7);
            vec3 at = 0.24 + 0.52 * r;
            at.x += 0.13 * sin(t * (1.0 + r.y * 0.8) + r.z * 6.2831);
            at.z += 0.13 * cos(t * (0.9 + r.x * 0.8) + r.y * 6.2831);
            vec3 to = (cell + at) * CELL - camFrac;
            float tc = dot(to, dir);
            if (tc > 1.5 && tc < dist - 0.35) {
                vec3 off = to - dir * tc;
                // a short upward streak: squeeze the distance measured upward
                off.y *= 0.55;
                float radius = max(0.030, tc * pxWorld * 1.6);
                float d2 = dot(off, off) / (radius * radius);
                if (d2 < 4.0) {
                    float fade = (1.0 - smoothstep(3.0, 5.5, abs(tc - hd))) * (1.0 - smoothstep(16.0, 28.0, tc));   // (far off they would read as stars)
                    float flicker = 0.55 + 0.45 * sin(t * (2.6 + 2.8 * r.x) + r.y * 6.2831);
                    float size = clamp(0.030 / radius, 0.55, 1.0);
                    light += mix(vec3(3.2, 0.66, 0.05), vec3(5.0, 1.9, 0.25), r.z) * (exp(-d2 * 2.2) * size * flicker * fade);
                }
            }
        }
        if (min(tMax.x, min(tMax.y, tMax.z)) > t1) break;
        if (tMax.x < tMax.y && tMax.x < tMax.z) { cell.x += stp.x; tMax.x += tDelta.x; }
        else if (tMax.y < tMax.z)               { cell.y += stp.y; tMax.y += tDelta.y; }
        else                                    { cell.z += stp.z; tMax.z += tDelta.z; }
    }
#ifdef NETHER
    light *= 0.6;
#endif
    return light * smoothstep(0.003, 0.04, h.b) * under;
}
#endif
