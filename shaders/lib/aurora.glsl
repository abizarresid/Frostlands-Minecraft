// Aurora borealis: slow green and violet curtains over the northern sky on clear nights in cold biomes.
// Drawn in the sky pass only (gbuffers_skybasic), so it costs nothing on land, by day, in rain or in mild biomes.
// Needs: sky.glsl (and common.glsl, uniforms.glsl before it).

#if AURORA_QUALITY == 0
const int AURORA_STEPS = 6;
#elif AURORA_QUALITY == 1
const int AURORA_STEPS = 10;
#else
const int AURORA_STEPS = 16;
#endif

// 0..1: only once the sky is properly dark, only when it's clear, only where it's cold
float auroraVisibility() {
    float dark = 1.0 - smoothstep(-0.26, -0.06, getSunHeight());
    float clear = 1.0 - smoothstep(0.02, 0.35, rainStrength);
    float cold = smoothstep(0.2, 0.8, hearthCold);
    return dark * clear * cold;
}

// The curtains as seen from below: thin folded ribbons running roughly east-west, with fine vertical rays along
// them. p is a spot on a flat sheet high above (the same spot at every height, so the curtains hang straight down).
float auroraRibbon(vec2 p, float t) {
    float warp = valueNoise(vec2(p.x * 0.55 + t, p.y * 0.35)) * 2.2
               + valueNoise(vec2(p.x * 1.6 - t * 1.7, p.y * 0.9 + 3.1)) * 0.6;
    float fold = 1.0 - abs(sin((p.y * 1.3 + warp) * 1.7));
    float ribbon = fold * fold * fold * fold;
    float rays = 0.5 + 0.5 * valueNoise(vec2(p.x * 7.0 + warp * 4.0, t * 5.0));
    return ribbon * rays;
}

// viewDir: normalised view-space direction. dither: 0..1 per pixel (steps between the layers).
vec3 getAurora(vec3 viewDir, float dither) {
    float vis = auroraVisibility();
    if (vis <= 0.001) return vec3(0.0);
    vec3 d = normalize(mat3(gbufferModelViewInverse) * viewDir);
    if (d.y < 0.03) return vec3(0.0);
    // where this ray meets a flat sheet one unit up; turned a little so the curtains don't follow the block grid.
    // North is -z, so the belt of curtains sits at negative p.y.
    vec2 q = mat2(0.966, -0.259, 0.259, 0.966) * (d.xz / d.y);
    float t = frameTimeCounter * 0.012;   // very slow: the folds drift and change over a minute or so

    vec3 col = vec3(0.0);
    for (int i = 0; i < AURORA_STEPS; i++) {
        float s = (float(i) + dither) / float(AURORA_STEPS);   // 0 = the curtain's bright lower edge, 1 = its top
        vec2 p = q * (1.0 + s * 1.0);
        float belt = (p.y + 2.2) / 1.5;
        belt = exp(-belt * belt);           // the auroral belt, low in the northern sky (about 25-40 degrees up)
        if (belt < 0.02) continue;
        // green low down, fading to a faint violet towards the top
        vec3 c = mix(vec3(0.10, 1.0, 0.42), vec3(0.50, 0.22, 1.0), smoothstep(0.25, 0.95, s));
        float profile = smoothstep(0.0, 0.08, s) * exp(-s * 2.2);
        col += c * auroraRibbon(p, t) * belt * profile;
    }
    col /= float(AURORA_STEPS);
    // a slow swell and fade over the whole display, and gone near the horizon (the haze is there anyway)
    float breathe = 0.7 + 0.3 * valueNoise(vec2(t * 4.0, 1.7));
    float horizon = smoothstep(0.03, 0.22, d.y);
    return col * vis * breathe * horizon * 0.35 * AURORA_BRIGHTNESS;
}
