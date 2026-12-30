// Water surface shape and underwater light patterns.

// Value noise with a smoother (quintic) curve, so the surface has no grid pattern
float smoothNoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Irregular ripples: several layers of noise, each rotated and drifting at its own speed
float waterHeight(vec2 p) {
    float t = frameTimeCounter;
    const mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
    vec2 wind = vec2(0.55, 0.22);

    float h = 0.0;
    float amp = 0.5;
    float freq = 0.32;
    vec2 q = p;
    for (int i = 0; i < 5; i++) {
        h += smoothNoise(q * freq + wind * t * (0.35 + 0.22 * float(i))) * amp;
        q = rot * q + vec2(13.7, 7.1);
        freq *= 1.95;
        amp *= 0.5;
    }
    return h;
}

// World-space normal of the water's top surface at p (world xz)
vec3 getWaterNormal(vec2 p, float dist) {
    const float e = 0.04;
    float h0 = waterHeight(p);
    float dx = (waterHeight(p + vec2(e, 0.0)) - h0) / e;
    float dz = (waterHeight(p + vec2(0.0, e)) - h0) / e;
    // calm the waves in the distance to avoid shimmering
    float s = 0.38 * WATER_WAVE_STRENGTH * (1.0 + rainStrength * 0.8) / (1.0 + dist * 0.02);
#if OLD_HALLS > 0 && !defined NETHER && !defined END
    float hall = hallAmount();
    if (hall > 0.0) s *= mix(1.0, 0.32, hall);
#endif
    return normalize(vec3(-dx * s, 1.0, -dz * s));
}

// Bright rippling lines that sunlight makes on the bottom of shallow water
float getCaustics(vec2 p) {
    float t = frameTimeCounter * 0.6;
    float c = 0.0;
    vec2 q = p * 1.1;
    for (int i = 0; i < 3; i++) {
        vec2 w = q + vec2(valueNoise(q * 0.9 + t), valueNoise(q * 0.9 - t + 3.7)) * 1.6;
        float n = valueNoise(w * 1.7);
        c += pow(1.0 - abs(n * 2.0 - 1.0), 8.0);
        q = q * 1.7 + 11.3;
        t *= 1.2;
    }
    return c / 3.0;
}

// ---------------------------------------------------------------------------------------------------------------
// Under the water (composite, while your head is under water). Needs sky.glsl and shadows.glsl.
// ---------------------------------------------------------------------------------------------------------------

// Where sunlight comes from once it has bent into the water (steeper than in the air). World space, pointing up
// toward the light. y <= 0 means no light from above.
vec3 underwaterLightDir() {
    vec3 L = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
    if (L.y <= 0.02) return vec3(0.0, -1.0, 0.0);
    return -refract(-L, vec3(0.0, 1.0, 0.0), 1.0 / 1.333);
}

// Push a point up along the light onto a flat plane, so a pattern stays the same along each beam of light:
// the shafts and the caustics line up with each other and lean with the sun.
vec2 alongLight(vec3 worldPos, vec3 Lw) {
    return worldPos.xz - Lw.xz / Lw.y * worldPos.y;
}

// The colour the water itself glows with when you swim: blue-green, brighter looking up toward the surface and
// darker looking down or deep down (skylight fades about one level per block of water above you).
vec3 underwaterFogColor(vec3 worldDir) {
    float eyeSky = eyeBrightnessSmooth.y / 240.0;
    vec3 light = getAmbientColor() * 2.3 + getDirectLightColor() * 0.22;
    float up = smoothstep(-0.7, 0.9, worldDir.y);
    vec3 deep = vec3(0.006, 0.040, 0.052);
    vec3 shallow = vec3(0.018, 0.105, 0.112);
#if OLD_HALLS > 0 && !defined NETHER && !defined END
    float hall = hallAmount();
    if (hall > 0.0) {
        deep = mix(deep, vec3(0.003, 0.026, 0.024), hall);
        shallow = mix(shallow, vec3(0.008, 0.058, 0.052), hall);
    }
#endif
    return mix(deep, shallow, up) * light * mix(0.22, 1.0, eyeSky) + vec3(0.0005, 0.0018, 0.0024);
}

// Soft light shafts: a short march through the water in front of you. Each step asks whether that spot is in
// a beam (a slow noise, lined up with the light) and in sunlight (one shadow-map tap, so ships' hulls and cliffs
// cast shadow shafts). 6 steps, dithered so they look like many more.
vec3 underwaterRays(vec3 playerDir, float dist, float noise, float density) {
    vec3 Lw = underwaterLightDir();
    if (Lw.y <= 0.0) return vec3(0.0);
    float marchLen = min(dist, 28.0);
    const int N = 6;
    float stepL = marchLen / float(N);
    float t = stepL * noise;
    float tm = frameTimeCounter;
    float acc = 0.0;
    for (int i = 0; i < N; i++) {
        vec3 p = playerDir * t;
        vec2 q = alongLight(p + cameraPosition, Lw);
        float n = valueNoise(q * 0.22 + vec2(tm * 0.10, tm * 0.04)) * 0.65
                + valueNoise(q * 0.61 - vec2(tm * 0.07, -tm * 0.05)) * 0.35;
        float beam = smoothstep(0.42, 0.82, n);
        acc += beam * getShadowFast(p) * exp(-t * 0.11 * density);
        t += stepL;
    }
    acc *= stepL / 28.0;
    // brighter looking toward the light (water scatters light mostly forward)
    float mu = max(dot(playerDir, Lw), 0.0);
    float phase = 0.35 + 1.4 * pow(mu, 6.0);
    float eyeSky = eyeBrightnessSmooth.y / 240.0;
    return getDirectLightColor() * vec3(0.30, 0.85, 0.80) * acc * phase * eyeSky * eyeSky * 0.55;
}

// Rippling sunlight on anything under the water, seen while swimming. Returns how much to brighten by.
float underwaterCaustics(vec3 playerPos, float dist) {
    vec3 Lw = underwaterLightDir();
    if (Lw.y <= 0.0 || dist > 40.0) return 0.0;
    float c = getCaustics(alongLight(playerPos + cameraPosition, Lw));
    float eyeSky = eyeBrightnessSmooth.y / 240.0;
    float sun = clamp(luminance(getDirectLightColor()) / 2.5, 0.0, 1.0);
    // a small step back toward the camera keeps the sample out of the block it lies on
    float lit = getShadowFast(playerPos * 0.98);
    return c * 2.2 * lit * sun * eyeSky * (1.0 - smoothstep(20.0, 40.0, dist));
}
