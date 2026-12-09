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

// Snowflakes that live in the world, not on the screen. The air around you is cut into cells about 1.6 blocks
// across, fixed to the world; some cells hold a flake. The whole field falls (about a block a second, faster in a
// snowstorm) and drifts with the wind, and every flake flutters on its own. The view ray steps through the cells
// near to far (a 3D DDA), so you walk past and through the flakes, near ones slide by faster than far ones, and a
// tree or wall closer than a flake hides it. Costs one hash per cell crossed; SNOW_RANGE sets how far it looks.
// worldDir: normalised view direction in world orientation. sceneDist: distance to what this pixel shows.
vec3 drawSnow(vec3 color, vec3 worldDir, float sceneDist, float amount) {
    if (amount <= 0.001) return color;
    const float CELL = 1.6;
    const float PERIOD = 512.0;                                // the field repeats every 512 cells (keeps floats small)
    float t = frameTimeCounter;
    // fixed speeds: the field's offset is speed * time, so a speed that followed the weather would make the whole
    // field lurch hundreds of blocks while rain or snow sets in (time runs up to an hour)
    const float fall = 0.95;                                   // blocks per second
    const vec2 wind = vec2(0.22, 0.09);                        // a steady drift
    // the camera in "field space": moving the camera up through the field = the field falling past it
    vec3 ro = cameraPosition + vec3(-wind.x * t, fall * t, -wind.y * t);
    ro = mod(ro, PERIOD * CELL);
    vec3 pos = ro / CELL;
    vec3 dir = worldDir;
    dir = mix(dir, vec3(1e-4), lessThan(abs(dir), vec3(1e-4)));   // no division by zero below

    float pxAngle = 2.0 / (gbufferProjection[1][1] * viewHeight);  // how wide one pixel is, in radians
    vec3 flakeCol = vec3(0.92, 0.95, 1.0) * (getAmbientColor() * 2.2 + getDirectLightColor() * 0.30 + 0.004);
    vec3 flakeTorch = winterTorch(eyeBrightnessSmooth.x / 240.0) * 0.4;
    float chance = clamp(amount, 0.0, 3.0) * 0.055;
    float maxDist = min(sceneDist, float(SNOW_RANGE));

    vec3 cell = floor(pos);
    vec3 stp = sign(dir);
    vec3 tDelta = abs(1.0 / dir);
    vec3 tMax = (cell + max(stp, 0.0) - pos) / dir;
    float T = 1.0;                                             // how much of what's behind still shows
    vec3 add = vec3(0.0);
    for (int i = 0; i < SNOW_RANGE * 2; i++) {
        float tEnter = min(min(tMax.x, tMax.y), tMax.z);       // where the ray leaves this cell, in cells
        vec3 id = mod(cell, PERIOD);
        float h = hash13(id);
        if (h < chance) {
            // where the flake sits in its cell, and its own flutter (side to side, and bobbing as it falls)
            vec3 j = vec3(hash13(id + 7.31), hash13(id + 13.17), hash13(id + 29.53)) - 0.5;
            float ph = h * 97.0;
            vec3 c = cell + 0.5 + j * 0.55 + vec3(sin(t * 1.7 + ph) * 0.16, sin(t * 1.1 + ph * 1.7) * 0.14, cos(t * 1.4 + ph * 0.6) * 0.16);
            float tc = dot(c - pos, dir);                      // closest point on the ray to the flake, in cells
            float dist = tc * CELL;                            // in blocks
            if (dist > 0.35 && dist < maxDist) {
                float off = length(pos + dir * tc - c) * CELL; // blocks between the ray and the flake
                float rFlake = 0.04 + 0.025 * hash13(id + 3.3);
                float r = max(rFlake, pxAngle * dist * 0.9);   // never thinner than a pixel (or it would crawl)
                float flake = smoothstep(r, r * 0.25, off);
                float a = flake * clamp(rFlake / r, 0.3, 1.0) * exp(-dist * 0.045) * smoothstep(0.35, 0.9, dist) * 0.85;
                vec3 fc = flakeCol + flakeTorch * exp(-dist * 0.12);
                fc = max(fc, color * 1.6 + 0.0015);            // a flake is always a little brighter than what's behind
                add += T * a * fc;
                T *= 1.0 - a;
            }
        }
        if (tEnter * CELL > maxDist || T < 0.05) break;
        // step into the next cell
        if (tMax.x < tMax.y && tMax.x < tMax.z) { cell.x += stp.x; tMax.x += tDelta.x; }
        else if (tMax.y < tMax.z)               { cell.y += stp.y; tMax.y += tDelta.y; }
        else                                    { cell.z += stp.z; tMax.z += tDelta.z; }
    }
    return color * T + add;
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
