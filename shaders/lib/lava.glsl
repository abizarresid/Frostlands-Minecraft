// Lava surface (terrain fragment shader, Hot Lava): a slow crust of darker plates with bright cracks on pools and
// streams, thick glowing ribbons pouring down the faces of falls. Worked out from world position, on Minecraft's
// 16-texel grid up close; far away it fades to its own average colour, so it never crawls. Returns linear HDR.
// Needs: common.glsl.

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

// x: distance to the crack between the two nearest plates, y: a number for this plate
vec2 lavaPlates(vec2 p) {
    vec2 n = floor(p);
    vec2 f = fract(p);
    float d1 = 8.0, d2 = 8.0;
    vec2 best = vec2(0.0);
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 cell = mod(n + g, 512.0);
            vec2 r = g + 0.22 + 0.56 * hash22(cell) - f;
            float d = dot(r, r);
            if (d < d1) { d2 = d1; d1 = d; best = cell; }
            else if (d < d2) d2 = d;
        }
    }
    return vec2(sqrt(d2) - sqrt(d1), hash12(best + 19.7));
}

// what far lava fades to (between the plain average and the average as the eye sees it after tonemapping, so it is no
// brighter far off than near; also what Distant Horizons' far lava is drawn as)
const vec3 LAVA_AVG_POOL = vec3(0.56, 0.15, 0.017);
const vec3 LAVA_AVG_FALL = vec3(0.95, 0.20, 0.018);

// worldPos: absolute position. faceNormal: the face's own world normal. pixelBlocks: how many blocks one pixel covers.
// texColor: the vanilla lava texture here (linear), for a touch of its grain.
vec3 lavaSurface(vec3 worldPos, vec3 faceNormal, float pixelBlocks, vec3 texColor, float time) {
    bool isFall = abs(faceNormal.y) < 0.5;
    float detailFade = smoothstep(0.045, 0.30, pixelBlocks);
    vec3 avg = isFall ? LAVA_AVG_FALL : LAVA_AVG_POOL;
    if (detailFade >= 0.995) return avg;

    vec2 uv = isFall ? vec2(abs(faceNormal.x) > abs(faceNormal.z) ? worldPos.z : worldPos.x, worldPos.y) : worldPos.xz;
    // whole texels with their edges softened by a pixel (and plain position once a texel is smaller than a pixel)
    vec2 tx = uv * 16.0, tf = fract(tx);
    float tw = clamp(pixelBlocks * 16.0, 0.001, 1.0);
    vec2 p = (floor(tx) + clamp(tf / tw, 0.0, 0.5) + clamp((tf - 1.0) / tw + 0.5, 0.0, 0.5)) / 16.0;

    vec3 rad;
    if (isFall) {
        // pouring: threads and ropes of melt, drawn out tall, sliding down (about 1.6 blocks a second), each layer at
        // its own pace, with darker clots carried along
        float flow = time * 0.56;
        float x = p.x + (valueNoise(vec2(p.x * 1.3, p.y * 0.5 + flow * 1.3)) - 0.5) * 0.35;
        float rope = valueNoise(vec2(x * 3.0, p.y * 0.40 + flow * 1.2));
        float thread = valueNoise(vec2(x * 7.5 + 5.0, p.y * 0.95 + flow * 2.6));
        float clot = valueNoise(vec2(x * 2.2 + 9.0, p.y * 1.5 + flow * 3.6));
        float t = smoothstep(0.34, 0.82, rope * 0.55 + thread * 0.30 + clot * 0.15);
        t = clamp(t + (hash12(mod(floor(vec2(p.x, p.y + time * 1.65) * 16.0), 512.0)) - 0.5) * 0.17 * (1.0 - detailFade), 0.0, 1.0);
        rad = mix(vec3(0.30, 0.026, 0.004), vec3(1.6, 0.23, 0.009), smoothstep(0.0, 0.55, t));
        rad = mix(rad, vec3(4.6, 1.30, 0.09), smoothstep(0.55, 1.0, t));
        float dark = (1.0 - smoothstep(0.10, 0.34, clot)) * (1.0 - smoothstep(0.30, 0.62, rope));
        rad = mix(rad, vec3(0.13, 0.012, 0.003), dark * 0.85 * (1.0 - detailFade));
    } else {
        // crust drifting slowly, its plates shifting against each other, torn open where it runs hot
        vec2 drift = vec2(time * 0.045, time * 0.028);
        vec2 wp = p * 0.72 + drift;
        vec2 warp = vec2(valueNoise(wp + vec2(0.0, time * 0.07)), valueNoise(wp * 1.18 + vec2(7.3, -time * 0.06))) - 0.5;
        vec2 jag = vec2(valueNoise(p * 2.6 + drift * 3.0 + 3.1), valueNoise(p * 2.6 + drift * 3.0 + 9.7)) - 0.5;
        vec2 cellP = p * 0.62 + warp * 0.85 + jag * 0.20 + drift * 0.62;
        float hot = smoothstep(0.28, 0.72, valueNoise(p * 0.16 - drift * 0.6 + 13.7));   // wide hotter and colder reaches
        float open = valueNoise(p * 0.90 - drift + 57.3);   // some seams gape, others have all but closed
        float melt = smoothstep(0.58, 0.82, valueNoise(p * 0.30 + warp * 0.8 + drift * 1.0 + 31.1) * 0.66 + hot * 0.34);   // broad open reaches

        vec2 vor = lavaPlates(cellP);
        float edge = vor.x, plate = vor.y;
        // cracks widen by a pixel and dim by as much, so a lake far off is no brighter than near
        float aa = clamp(pixelBlocks * 0.7, 0.004, 0.22);
        float width = (0.07 + 0.13 * hot) * mix(0.45, 1.40, smoothstep(0.2, 0.8, open)) + 0.30 * melt;
        float coreW = width * 0.45, glowW = width * 1.6;
        float core = (1.0 - smoothstep(max(coreW - aa - 0.02, 0.0), coreW + aa + 0.02, edge)) * coreW / max(coreW, aa);
        float glow = (1.0 - smoothstep(max(glowW * 0.2 - aa, 0.0), glowW + aa * 1.5, edge)) * glowW / max(glowW, aa * 1.5);

        float grain = valueNoise(p * 4.3 + jag * 2.0 + plate * 5.0) * 0.7 + hash12(mod(floor((p + drift) * 16.0), 512.0)) * 0.3;
        float temp = plate * 0.45 + grain * 0.55;
        float pulse = 1.0 + 0.09 * sin(time * 1.25 + dot(mod(p, 64.0), vec2(3.0, 2.0) * (6.2831853 / 64.0)) + plate * 6.2831853);

        vec3 crust = mix(vec3(0.022, 0.0085, 0.0080), vec3(0.27, 0.024, 0.0032), temp * temp * (0.30 + 0.70 * hot));   // charcoal to dull red
        // a faint inner fire through hairlines in the plates, so that even one block of lava on its own glows
        float vein = 1.0 - smoothstep(0.0, 0.07, abs(valueNoise(p * 2.3 + warp * 3.0 + drift * 2.0 + 71.0) - 0.5));
        crust += vec3(0.38, 0.036, 0.003) * vein * (0.35 + 0.65 * grain) * (0.4 + 0.6 * hot);
        rad = mix(crust, vec3(2.2, 0.33, 0.011), glow * (0.22 + 0.33 * open + 0.45 * hot));
        rad = mix(rad, vec3(5.4, 1.55, 0.10) * pulse, clamp(core * (0.25 + 0.55 * hot + 0.35 * open), 0.0, 1.0));
        // open melt: no crust at all, slowly churning
        if (melt > 0.0) {
            float churn = valueNoise(p * 1.7 + warp * 2.5 + vec2(time * 0.11, -time * 0.08));
            vec3 molten = mix(vec3(0.85, 0.095, 0.005), vec3(3.6, 0.80, 0.035), smoothstep(0.34, 0.76, churn)) * (0.72 + 0.56 * grain);
            // (the plates' middles hold out longest: rafts of crust in the melt)
            rad = mix(rad, molten * pulse, melt * melt * (1.0 - 0.75 * smoothstep(0.18, 0.55, edge) * (1.0 - smoothstep(0.75, 1.0, melt))));
        }
    }
    rad *= mix(0.88, 1.12, clamp(luminance(texColor) * 1.6, 0.0, 1.0));
    return mix(rad, avg, detailFade);
}
