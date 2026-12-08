// Winter: how cold it is where you stand, drifting snowflakes, frost on the screen edges, and glassy ice.
// Needs: sky.glsl (and common.glsl, uniforms.glsl before it).

// 1 in snowy biomes, 0 in mild ones, below 0 in hot ones (deserts, savannas). Worked out from the biome in
// shaders.properties and eased over several seconds, so crossing a biome border fades snow and frost in and out.
uniform float hearthCold;

// torchlight colour, the same curve as lighting.glsl (that file isn't included everywhere this one is)
vec3 winterTorch(float b) { return TORCH_COLOR * (pow(b, 3.0) * 1.5 + pow(b, 8.0) * 1.6) * TORCH_BRIGHTNESS; }

float coldAmount() { return clamp(hearthCold, 0.0, 1.0); }
float warmAmount() { return clamp(-hearthCold, 0.0, 1.0); }

// --------------------------------------------------------------------------------------------------------------
// Snowflakes
// --------------------------------------------------------------------------------------------------------------
// How much snow is in the air: a light flurry anywhere that isn't hot, much more in snowy biomes, at night, and
// when it is actually snowing. Only outdoors (no snow falls in caves or houses).
float snowAmount() {
#if defined NETHER || defined END
    return 0.0;
#else
    float h = getSunHeight();
    float night = getNightFactor(h);
    float cold = coldAmount();
    float eyeSky = eyeBrightnessSmooth.y / 240.0;
    float outdoor = smoothstep(0.35, 0.8, eyeSky);
    float a = mix(0.15, 1.0, cold) * mix(0.7, 1.0, night);
    a *= 1.0 + rainStrength * cold * 1.6;           // snowing: a proper snowfall
    a *= 1.0 - rainStrength * (1.0 - cold);         // raining in a mild biome: rain, not snow
    return a * outdoor * (1.0 - warmAmount()) * SNOW_AMOUNT;
#endif
}

// Snowflakes on four invisible cylinders around you (4, 8, 16 and 32 blocks out). Each cylinder is cut into cells
// of about a block, some of which hold one flake. Flakes behind the scene (a tree or wall closer than the cylinder)
// are hidden, so they fall in front of nearby things and behind them correctly. Cheap: no texture reads, one atan.
// worldDir: normalised view direction in world orientation. sceneDist: distance to what this pixel shows.
vec3 drawSnow(vec3 color, vec3 worldDir, float sceneDist, float amount) {
    if (amount <= 0.001) return color;
    float hz = length(worldDir.xz);
    if (hz < 0.12) return color;                               // straight up or down: no flakes (the cylinders squash)
    float ang = atan(worldDir.z, worldDir.x) * 0.15915494 + 0.5;   // 0..1 around you, fixed to the world
    float pxAngle = 2.0 / (gbufferProjection[1][1] * viewHeight); // how wide one pixel is, in radians
    float t = frameTimeCounter;

    // the flakes are lit like snow: sky light, a little sun or moon, and torchlight near you
    vec3 flakeCol = vec3(0.92, 0.95, 1.0) * (getAmbientColor() * 2.2 + getDirectLightColor() * 0.30 + 0.004);
    vec3 flakeTorch = winterTorch(eyeBrightnessSmooth.x / 240.0) * 0.4;   // a fire near you lights only the near flakes
    float vertFade = smoothstep(0.12, 0.35, hz);
    float density = clamp(amount, 0.0, 3.0);

    // far to near, so near flakes sit on top
    for (int i = 3; i >= 0; i--) {
        float R = 4.0 * exp2(float(i));
        float rayLen = R / hz;
        if (rayLen > sceneDist) continue;                     // this cylinder is behind the scene here
        vec3 p = worldDir * rayLen;
        const float CELL = 1.1;
        float cells = floor(6.2831853 * R / CELL);
        float fi = float(i);
        // falling at about a block a second (a bit faster in a snowstorm), swaying in the wind
        float fall = t * (0.9 + 0.18 * fi + rainStrength * 0.8);
        float y = (p.y + cameraPosition.y + fall) / CELL;
        float sway = sin(t * 0.55 + y * 0.45 + fi * 1.7) * 0.35 + t * 0.06 * (1.0 + rainStrength);
        vec2 g = vec2(ang * cells + sway, y);
        vec2 id = floor(g);
        id.x = mod(id.x, cells);                              // no seam where the circle closes
        float h = hash12(id + fi * 37.17);
        float chance = density * 0.18 * (1.0 - fi * 0.15);
        if (h > chance) continue;
        vec2 jitter = vec2(hash12(id + 7.31 + fi), hash12(id + 13.17 + fi)) - 0.5;
        jitter = jitter * 0.6 + vec2(sin(t * 1.3 + h * 61.0), cos(t * 0.9 + h * 37.0)) * 0.12;
        vec2 d = fract(g) - 0.5 - jitter;
        // a flake is about 0.05 blocks across, but never thinner than a pixel (or it would sparkle and crawl)
        float pxCells = pxAngle * rayLen / CELL;
        float rFlake = (0.045 + 0.02 * hash12(id + 3.3)) / CELL;
        float r = max(rFlake, pxCells * 0.9);
        float flake = smoothstep(r, r * 0.25, length(d));
        // tiny far flakes are fainter, and the haze swallows the farthest ones
        float alpha = flake * clamp(rFlake / r, 0.35, 1.0) * exp(-rayLen * 0.025) * vertFade * 0.85;
        // a flake catches light: always a little brighter than what's behind it, so it shows at night too
        vec3 fc = flakeCol + flakeTorch * exp(-rayLen * 0.12);
        color = mix(color, max(fc, color * 1.6 + 0.0015), alpha);
    }
    return color;
}

// --------------------------------------------------------------------------------------------------------------
// Frost at the screen edges
// --------------------------------------------------------------------------------------------------------------
// 0..1: strongest in the dark (at night, in caves, in dark halls like Krampus' Keep) and in snowy biomes;
// gone in daylight, by a fire or torch, under water, and in hot places.
float frostAmount() {
#if defined NETHER || defined END
    return 0.0;
#else
    if (isEyeInWater != 0) return 0.0;
    float h = getSunHeight();
    float eyeSky = eyeBrightnessSmooth.y / 240.0;
    float eyeBlock = eyeBrightnessSmooth.x / 240.0;
    float light = max(eyeSky * getDayFactor(h), eyeBlock * 0.85);   // daylight on you, or a fire nearby
    float dark = 1.0 - smoothstep(0.12, 0.65, light);
    float cold = coldAmount();
    float f = dark * mix(0.3, 1.0, cold) + cold * rainStrength * 0.35;
    return clamp(f * (1.0 - warmAmount()) * FROST_STRENGTH, 0.0, 1.6);
#endif
}

// How frosted this spot of the screen is: x = milky frost cover, y = bright ice crystals (needles growing in from
// the edge, and feathery veins). amount = frostAmount(). Also returns a small offset for the frosted-glass bend.
vec2 frostMask(vec2 uv, float amount, out vec2 bend) {
    bend = vec2(0.0);
    float aspect = viewWidth / viewHeight;
    vec2 c = (uv - 0.5) * vec2(aspect, 1.0);
    // 0 in the middle, 1 at the corners (corners frost first, then the edges)
    float r = length(c) / length(vec2(aspect, 1.0) * 0.5);
    float reach = clamp(amount, 0.0, 1.6) * 0.27;              // how far the frost creeps in (never past ~40%)
    if (r < 1.0 - reach - 0.10) return vec2(0.0);
    vec2 p = c * 7.0;
    float n1 = valueNoise(p);
    float n2 = valueNoise(p * 2.9 + 5.2);
    float n3 = valueNoise(p * 8.5 + 11.7);
    // an uneven, feathery border
    float edge = r + (n1 - 0.5) * 0.16 + (n2 - 0.5) * 0.06;
    float m = smoothstep(1.0 - reach, 1.0 - reach + 0.10, edge);
    if (m <= 0.0) return vec2(0.0);
    // needles: a pattern that only changes around the screen, not along the radius, so it makes streaks pointing in
    vec2 dirR = c / max(length(c), 1e-4);
    float nn = valueNoise(dirR * 26.0 + r * 1.8);
    float needles = pow(1.0 - abs(nn * 2.0 - 1.0), 10.0) * smoothstep(0.0, 0.5, m);
    // feathery veins
    float veins = pow(1.0 - abs(n2 * 2.0 - 1.0), 14.0) * 0.35 + pow(1.0 - abs(n3 * 2.0 - 1.0), 16.0) * 0.25;
    bend = (vec2(n2, n3) - 0.5) * 0.008 * m;
    float cover = m * (0.45 + 0.35 * n3);
    float crystals = clamp((needles + veins) * m, 0.0, 1.0);
    return vec2(cover, crystals);
}

// Paint the frost over the final image (colour 0..1, linear). mask from frostMask().
vec3 applyFrost(vec3 color, vec2 uv, vec2 mask) {
    if (mask.x <= 0.0 && mask.y <= 0.0) return color;
    float lum = luminance(color);
    // icy, a little milky: what's behind stays visible, just colder and softer. Brightness follows the scene, so
    // frost at night stays dim instead of turning into a grey fog.
    vec3 frosted = vec3(lum) * vec3(0.82, 0.92, 1.05) * 1.15 + vec3(0.010, 0.013, 0.018);
    color = mix(color, frosted, mask.x * 0.6);
    vec3 iceWhite = vec3(0.86, 0.93, 1.0);
    color += iceWhite * mask.y * (0.04 + 0.28 * sqrt(lum));
    // a few glints in the frost
    float spark = step(0.996, hash12(floor(uv * vec2(viewWidth, viewHeight) * 0.5)));
    color += spark * mask.x * (0.08 + 0.3 * sqrt(lum)) * iceWhite;
    return color;
}

// --------------------------------------------------------------------------------------------------------------
// Glassy, frosty ice
// --------------------------------------------------------------------------------------------------------------
// Keeps the vanilla texture (lit = the normally lit block) and adds: a sky reflection that grows at glancing
// angles, a soft sun or moon highlight, milky frosted patches, and a few sparkles that wink as you move.
// viewPos: view space. n: view-space normal. worldPos: absolute world position. lm: (block, sky) light.
// fresnel is returned so see-through ice can turn more opaque where it reflects.
vec3 iceShine(vec3 lit, vec3 viewPos, vec3 n, vec3 worldPos, vec2 lm, out float fresnel) {
    vec3 V = normalize(viewPos);
    float cosT = clamp(dot(-V, n), 0.0, 1.0);
    fresnel = 0.03 + 0.97 * pow(1.0 - cosT, 5.0);
    float sky = lm.y * lm.y;

    // frosted patches: rougher, whiter, and less mirror-like
    float frost = smoothstep(0.40, 0.85, valueNoise3D(worldPos * 1.6));

    vec3 R = reflect(V, n);
    vec3 refl = getSkyColor(R) * (sky * 0.9 + 0.05);
    vec3 col = mix(lit, refl, fresnel * (1.0 - 0.6 * frost) * 0.55);
    col += getAmbientColor() * sky * frost * 0.05 * vec3(0.90, 0.97, 1.06);

    vec3 L = normalize(shadowLightPosition);
    float NdotL = max(dot(n, L), 0.0);
    float sunVis = smoothstep(0.02, 0.25, lm.y);
    vec3 H = normalize(L - V);
    float spec = pow(max(dot(n, H), 0.0), mix(300.0, 40.0, frost)) * mix(1.2, 0.25, frost);
    col += getDirectLightColor() * spec * NdotL * sunVis * 0.5;

    // sparkles: tiny glints at fixed spots that wink on and off as your view direction changes
    float dist = length(viewPos);
    if (dist < 24.0) {
        vec3 cell = floor(worldPos * 16.0 + 0.001);
        float hs = hash13(cell);
        if (hs > 0.975) {
            vec3 Vw = mat3(gbufferModelViewInverse) * V;
            float wink = hash13(cell + floor(Vw * 9.0 + frameTimeCounter * 0.4) * 17.0);
            float glint = step(0.6, wink) * (1.0 - smoothstep(12.0, 24.0, dist));
            vec3 glintLight = getDirectLightColor() * (0.25 + NdotL) * sunVis + winterTorch(lm.x) * 0.6
                            + getAmbientColor() * sky * 0.4;
            col += glintLight * glint * 1.6;
        }
    }
    return col;
}
