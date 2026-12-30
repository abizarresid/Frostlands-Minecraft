// Winter: how cold it is where you stand, drifting snowflakes, frost on the screen edges, snow settled on the tops
// of blocks, and glassy ice.
// Needs: sky.glsl (and common.glsl, uniforms.glsl before it).

// hearthCold (uniforms.glsl): 1 in snowy biomes, 0 in mild ones, below 0 in hot ones. Worked out from the biome in
// shaders.properties and eased over several seconds, so crossing a biome border fades snow and frost in and out.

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
    // Under a clear sky only a few stray flakes drift about (blown off trees and roofs); real snowfall needs weather.
    float a = mix(0.03, 0.3, cold) * mix(0.85, 1.0, night);
    a += rainStrength * cold * 1.9;                 // snowing: a proper snowfall
    a *= 1.0 - rainStrength * (1.0 - cold);         // raining in a mild biome: rain, not snow
    return a * outdoor * (1.0 - warmAmount()) * SNOW_AMOUNT;
#endif
}

// How hard it is snowing, for blizzards: about 0.6 in any snowfall in a snowy biome, 1 in a snowy thunderstorm
// (more with Blizzard Strength above 1). 0 in rain, in mild biomes, and with Blizzards off.
float blizzardAmount() {
#if defined NETHER || defined END || !defined BLIZZARDS
    return 0.0;
#else
    float storm = rainStrength * (0.6 + 0.4 * thunderStrength);
    return storm * smoothstep(0.3, 0.9, hearthCold) * BLIZZARD_STRENGTH;
#endif
}

#if defined BLIZZARDS && !defined NETHER && !defined END
// Blizzard whiteout: the snow-filled air closes in a few blocks out, and the sky goes white-grey. dist: how far away
// this pixel is (very far for the sky). Only outdoors: from inside a house or a cave you aren't standing in the storm.
vec3 blizzardFog(vec3 color, float dist, float amount) {
    float outdoor = smoothstep(0.3, 0.8, eyeBrightnessSmooth.y / 240.0);
    float fog = (1.0 - exp(-max(dist - 3.0, 0.0) * 0.05 * amount)) * min(amount, 1.0) * 0.92 * outdoor;
    vec3 fogCol = vec3(luminance(getAmbientColor())) * vec3(0.90, 0.94, 1.0) * 1.5 + getDirectLightColor() * 0.04 + 0.002;
    return mix(color, fogCol, fog);
}
#endif

// One field of snowflakes that lives in the world, not on the screen. The air is cut into cells about 1.6 blocks
// across, fixed to the world; some cells hold a flake. The whole field moves (offset: how far it has moved, in
// blocks; vel: how fast it is moving now) and every flake flutters on its own. The view ray steps through the cells
// near to far (a 3D DDA), so you walk past and through the flakes, near ones slide by faster than far ones, and a
// tree or wall closer than a flake hides it. SNOW_RANGE sets how far it looks.
// v1.8.10: where flakes are few (any weather but a real snowfall) the ray steps through bricks of 4 or 2 cells a side,
// each holding at most one flake, at a random cell in it: the same number of flakes for a quarter of the steps. It was
// about 30 steps on every outdoor pixel, mostly through empty air. Costs one hash per brick crossed.
// streak: seconds of motion blur (0 = round flakes; in a blizzard they streak along the wind).
// T and add carry what's behind (still showing) and the light the flakes add.
void snowField(inout float T, inout vec3 add, vec3 color, vec3 dir, float maxDist, vec3 offset, vec3 vel,
               float chance, float streak, float flutter, float seed, vec3 flakeCol, vec3 flakeTorch, float pxAngle) {
    const float CELL = 1.6;
    const float PERIOD = 512.0;                                // the field repeats every 512 cells (keeps floats small)
    float t = frameTimeCounter;
    // the camera in "field space": the field moving past the camera = the camera moving the other way through it
    vec3 pos = mod(cameraPosition - offset, PERIOD * CELL) / CELL;

    // the streak: along the field's motion as seen across the view ray, half its length either side of the flake
    vec3 sv = vel - dir * dot(vel, dir);
    float svLen = length(sv);
    vec3 su = svLen > 1e-4 ? sv / svLen : vec3(0.0, 1.0, 0.0);
    float halfLen = min(svLen * streak, 0.3);                  // blocks (kept inside the flake's cell)

    // how many cells a side each brick has: as many as still leave half a flake or less to a brick on average
    float side = chance <= 0.008 ? 4.0 : (chance <= 0.07 ? 2.0 : 1.0);
    float held = chance * side * side * side;                  // the chance that a brick holds its flake
    float period = PERIOD / side;
    vec3 cell = floor(pos / side);                             // (the brick's own coordinates)
    vec3 stp = sign(dir);
    vec3 tDelta = abs(side / dir);
    vec3 tMax = ((cell + max(stp, 0.0)) * side - pos) / dir;
    for (int i = 0; i < SNOW_RANGE * 2; i++) {
        float tExit = min(min(tMax.x, tMax.y), tMax.z);        // where the ray leaves this brick, in cells
        vec3 id = mod(cell, period) + seed;
        float h = hash13(id);
        if (h < held) {
            // where the flake sits in its cell, and its own flutter (side to side, and bobbing as it falls)
            vec3 j = vec3(hash13(id + 7.31), hash13(id + 13.17), hash13(id + 29.53)) - 0.5;
            vec3 home = cell + 0.5;
            if (side > 1.0) {
                // which cell of the brick it is in
                home = cell * side + floor(vec3(hash13(id + 53.3), hash13(id + 61.9), hash13(id + 71.1)) * side) + 0.5;
                h /= side * side * side;                       // (spread over the same range as before, for its sway)
            }
            float ph = h * 97.0;
            // every flake sways at its own slow pace, wide and lazy, the way real flakes drift and tumble
            float fr = 0.55 + 0.5 * hash13(id + 41.7);
            vec3 c = home + j * (0.45 - halfLen) + flutter * vec3(sin(t * fr + ph) * 0.22, sin(t * fr * 1.3 + ph * 1.7) * 0.10, cos(t * fr * 0.8 + ph * 0.6) * 0.22);
            float tc = dot(c - pos, dir);                      // closest point on the ray to the flake, in cells
            float dist = tc * CELL;                            // in blocks
            if (dist > 0.3 && dist < maxDist) {
                vec3 w = (pos + dir * tc - c) * CELL;          // from the flake to the ray, in blocks
                float along = dot(w, su);
                float beyond = max(abs(along) - halfLen, 0.0);
                float off = sqrt(max(dot(w, w) - along * along, 0.0) + beyond * beyond);
                // mostly tiny flakes, now and then a bigger clump
                float rFlake = 0.02 + 0.05 * pow(hash13(id + 3.3), 3.0);
                float r = max(rFlake, pxAngle * dist * 0.9);   // never thinner than a pixel (or it would crawl)
                // flakes right in front of your eyes are out of focus: a bigger, much fainter soft blur, so they
                // don't crowd the screen
                float focus = smoothstep(0.5, 2.5, dist);
                r *= mix(2.0, 1.0, focus);
                float q = off / r;
                float flake = exp(-q * q * 2.5);               // soft edge, no hard disc
                float a = flake * clamp(rFlake / r, 0.15, 1.0) * exp(-dist * 0.045) * mix(0.2, 1.0, focus) * 0.8;
                a *= rFlake / (rFlake + halfLen * 0.35);       // a streak spreads the same flake over more sky
                vec3 fc = flakeCol + flakeTorch * exp(-dist * 0.12);
                // lit like snow: white against dark trees, only a touch brighter than a bright sky (not glowing)
                fc = max(fc, color * 1.08 + 0.001);
                add += T * a * fc;
                T *= 1.0 - a;
            }
        }
        if (tExit * CELL > maxDist || T < 0.05) break;
        // step into the next cell
        if (tMax.x < tMax.y && tMax.x < tMax.z) { cell.x += stp.x; tMax.x += tDelta.x; }
        else if (tMax.y < tMax.z)               { cell.y += stp.y; tMax.y += tDelta.y; }
        else                                    { cell.z += stp.z; tMax.z += tDelta.z; }
    }
}

// Drifting snowflakes. Calm weather: one field drifting down at about a block a second. A blizzard (blizzard from
// blizzardAmount()) swaps in a second field driven sideways by gusting wind, with faster, slanting, streaking flakes.
// The two fields have fixed speeds and cross-fade: a field's position is speed * time, so a speed that followed the
// weather would make the whole field lurch hundreds of blocks while a storm sets in (time runs up to an hour).
// worldDir: normalised view direction in world orientation. sceneDist: distance to what this pixel shows.
vec3 drawSnow(vec3 color, vec3 worldDir, float sceneDist, float amount, float blizzard) {
    if (amount <= 0.001) return color;
    float t = frameTimeCounter;
    vec3 dir = worldDir;
    dir = mix(dir, vec3(1e-4), lessThan(abs(dir), vec3(1e-4)));   // no division by zero in the DDA

    float pxAngle = 2.0 / (gbufferProjection[1][1] * viewHeight);  // how wide one pixel is, in radians
    vec3 flakeCol = vec3(0.92, 0.95, 1.0) * (getAmbientColor() * 2.2 + getDirectLightColor() * 0.30 + 0.004);
    vec3 flakeTorch = winterTorch(eyeBrightnessSmooth.x / 240.0) * 0.4;
    float chance = clamp(amount, 0.0, 3.0) * 0.045;
    float maxDist = min(sceneDist, float(SNOW_RANGE));
    float storm = smoothstep(0.3, 0.55, blizzard);             // 0 = calm drift, 1 = the blizzard field (both only while it changes)

    float T = 1.0;                                             // how much of what's behind still shows
    vec3 add = vec3(0.0);
    if (storm < 0.999) {
        // Two fields falling at different speeds, so the snow doesn't come down as one rigid sheet: light flakes
        // drift slowly, heavier ones overtake them. The faster field only reaches part way out (far flakes barely
        // move on screen anyway), which keeps the cost down.
        const vec2 wind = vec2(0.22, 0.09);                    // a steady drift
        vec3 velA = vec3(wind.x, -0.8, wind.y);                // blocks per second
        snowField(T, add, color, dir, maxDist, velA * t, velA, chance * 0.55 * (1.0 - storm), 0.0, 1.0, 0.0,
                  flakeCol, flakeTorch, pxAngle);
        vec3 velB = vec3(wind.x * 1.4, -1.3, wind.y * 0.6);
        snowField(T, add, color, dir, maxDist * 0.6, velB * t, velB, chance * 0.45 * (1.0 - storm), 0.0, 0.7, 57.0,
                  flakeCol, flakeTorch, pxAngle);
    }
#ifdef BLIZZARDS
    if (storm > 0.001) {
        // wind of 3-6 blocks a second in slow gusts (offset = the integral of the speed, so gusts don't jolt it)
        const vec2 wdir = vec2(0.925, 0.380);
        float hOff = 4.5 * t + 3.0 * sin(t * 0.5);
        float hVel = 4.5 + 1.5 * cos(t * 0.5);
        const float fall = 2.2;
        vec3 off = vec3(wdir.x * hOff, -fall * t, wdir.y * hOff);
        vec3 vel = vec3(wdir.x * hVel, -fall, wdir.y * hVel);
        float b = clamp(blizzard, 0.0, 1.5);
        snowField(T, add, color, dir, maxDist, off, vel, chance * storm * (1.0 + 0.8 * b), 0.045 * b, 0.35, 101.0,
                  flakeCol, flakeTorch, pxAngle);
    }
#endif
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
// Frosty breath
// --------------------------------------------------------------------------------------------------------------
// 0..1: in cold biomes, out of the water, not right by a fire; a little stronger at night. hearthPace
// (shaders.properties) is 1 while you move faster than walking pace (sprinting), eased.
float breathAmount() {
#if defined NETHER || defined END
    return 0.0;
#else
    if (isEyeInWater != 0) return 0.0;
    float fire = smoothstep(0.55, 0.9, eyeBrightnessSmooth.x / 240.0);
    float night = getNightFactor(getSunHeight());
    return coldAmount() * (1.0 - 0.8 * fire) * mix(0.75, 1.0, night) * BREATH_STRENGTH;
#endif
}

// One puff of breath, age 0..1 over its life. p: screen position from the bottom centre, in screen heights.
float breathPuff(vec2 p, float age, float seed, float size) {
    if (age <= 0.0 || age >= 1.0) return 0.0;
    // it leaves just below the bottom of the screen, rises a little, drifts to one side and spreads out
    vec2 c = vec2((seed - 0.5) * 0.08 + (seed - 0.5) * age * 0.10, -0.05 + age * 0.15 * size);
    float r = (0.06 + age * 0.14) * size;
    vec2 d = (p - c) / r;
    float m = exp(-dot(d, d) * 1.8);
    if (m < 0.01) return 0.0;
    // wispy, not a round blob: two layers of noise that slowly churn as it spreads
    float n = valueNoise(p * 9.0 / size + vec2(seed * 13.0, -age * 2.0)) * 0.6
            + valueNoise(p * 21.0 / size + vec2(seed * 7.0 + age * 1.5, 3.1)) * 0.4;
    float life = smoothstep(0.0, 0.12, age) * (1.0 - smoothstep(0.25, 1.0, age));
    return m * smoothstep(0.25, 0.75, n) * life;
}

// Paint the breath over the final image (colour 0..1, after tone mapping). amount = breathAmount().
// Every few seconds a soft puff at the bottom of the screen; sprinting: quicker, bigger puffs.
vec3 applyBreath(vec3 color, vec2 uv, float amount) {
    vec2 p = vec2((uv.x - 0.5) * viewWidth / viewHeight, uv.y);
    if (abs(p.x) > 0.45 || p.y > 0.42) return color;       // only near the bottom middle of the screen
    float t = frameTimeCounter;
    // calm: one breath about every 4.2 s, each lasting ~1.8 s, started at a slightly different moment each time
    float calmN = floor(t / 4.2);
    float calmSeed = hash12(vec2(calmN, 5.3));
    float calm = breathPuff(p, (t - calmN * 4.2 - calmSeed * 0.9) / 1.8, calmSeed, 1.0);
    // sprinting: hard breaths about every 1.7 s, bigger and quicker (a separate rhythm, so nothing jumps when you
    // start or stop running; the two fade into each other)
    float runN = floor(t / 1.7);
    float runSeed = hash12(vec2(runN, 11.9));
    float run = breathPuff(p, (t - runN * 1.7 - runSeed * 0.3) / 1.2, runSeed, 1.3);
    float pace = clamp(hearthPace, 0.0, 1.0);
    float m = clamp(calm * (1.0 - 0.6 * pace) + run * pace, 0.0, 1.0) * amount;
    if (m <= 0.001) return color;
    // a soft, pale haze lit like the air around you: faint at night and in caves, never a bright white blob
    float eyeSky = eyeBrightnessSmooth.y / 240.0;
    float light = clamp(eyeSky * (0.25 + 0.75 * getDayFactor(getSunHeight())) + eyeBrightnessSmooth.x / 240.0 * 0.6, 0.12, 1.0);
    vec3 haze = mix(color, vec3(luminance(color)), 0.4) + vec3(0.86, 0.90, 0.95) * 0.16 * light;
    return mix(color, haze, m * 0.30);
}

// --------------------------------------------------------------------------------------------------------------
// Light pillars
// --------------------------------------------------------------------------------------------------------------
// 0..1: on clear, cold nights (flat ice crystals hang in still, freezing air and mirror lamps below them into
// columns). Gone in daylight, in snow or rain, in mild biomes and under water. The same for the whole screen, so the
// pillar passes (composite.glsl marks the lights, final.glsl draws the columns) cost nothing when it's 0.
float pillarAmount() {
#if defined NETHER || defined END || !defined LIGHT_PILLARS
    return 0.0;
#else
    if (isEyeInWater != 0) return 0.0;
    float dark = 1.0 - smoothstep(-0.26, -0.06, getSunHeight());
    float clear = 1.0 - smoothstep(0.02, 0.35, rainStrength);
    float cold = smoothstep(0.7, 1.0, hearthCold);
    return dark * clear * cold;
#endif
}

// --------------------------------------------------------------------------------------------------------------
// Snow cover
// --------------------------------------------------------------------------------------------------------------
// Snow settled on the tops of leaves, logs, fences, walls and roofs, so builds look snowbound without real snow
// layers. Only where it snows: hearthCold is 1 there and at most ~0.93 anywhere it rains instead, so the cover fades
// in over the last few hundredths. The biome is only known where you stand (shaders get no biome per block), so the
// cover also thins out with distance: past ~40 blocks it fades, and it is gone by the edge of the loaded world. That
// keeps a snowy/mild border from covering a whole valley, and leaves no white rim against Distant Horizons' far land.
// Only under the open sky (sky light 15, half at 14: not inside houses, under roofs or deep in a tree), only on faces
// that look up (soft edge), and it melts by bright block light (12 and up), like vanilla snow beside a torch.
// Patchy in clear weather (about half the tops), nearly all of them once it has been snowing a while (hearthSnowfall).
// worldPos: absolute world position. geoNormal: the face's own world-space normal (before any texture bumps).
// lm: (block, sky) light. dist: distance from the camera. id: block id. Returns 0..1, how much of this spot is snow.
float snowCover(vec3 worldPos, vec3 geoNormal, vec2 lm, float dist, int id) {
#if defined NETHER || defined END || !defined SNOW_COVER
    return 0.0;
#else
    if (id == ID_WATER || id == ID_LAVA || id == ID_EMISSIVE || id == ID_FIRE || id == ID_TWINKLE || id == ID_ICE || id == ID_PLANT || id == ID_PLANT_TOP
        || id == ID_WATER_PLANT || id == ID_NO_SNOW) return 0.0;
    float cold = smoothstep(0.92, 1.0, hearthCold);
    float up = smoothstep(0.55, 0.9, geoNormal.y);
    float sky = smoothstep(0.86, 0.97, lm.y);
    float melt = 1.0 - smoothstep(0.75, 0.86, lm.x);
    float distFade = 1.0 - smoothstep(40.0, max(far * 0.85, 96.0), dist);
    float amount = cold * up * sky * melt * distFade * SNOW_COVER_AMOUNT;
    if (amount <= 0.001) return 0.0;
    // the pattern sits on the block texture's own pixel grid (16 per block), so edges look like Minecraft, not paint;
    // each layer (roof, then the eaves below) gets its own pattern
    vec2 q = floor(worldPos.xz * 16.0) / 16.0 + floor(worldPos.y - 0.1) * vec2(3.71, 5.13);
    float n = valueNoise(q * 0.55) * 0.65 + valueNoise(q * 2.1 + 17.3) * 0.35;
    float settled = mix(0.50, 0.70, clamp(hearthSnowfall, 0.0, 1.0)) * amount;
    return smoothstep(n - 0.06, n + 0.06, settled);
#endif
}

// The colour of the settled snow: the vanilla snow texture's own (linear average 0.95, 0.99, 0.99, its texels
// within 4% of each other), with the same faint per-texel speckle, so it lights exactly like a real snow block.
vec3 snowCoverColor(vec3 worldPos, vec3 geoNormal) {
    float speck = hash13(floor(worldPos * 16.0 - geoNormal * 0.05) + 0.5);
    return vec3(0.95, 0.993, 0.993) * (0.96 + 0.04 * speck);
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
