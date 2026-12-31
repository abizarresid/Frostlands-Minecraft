// Needs: sky.glsl, and shadows.glsl unless NO_SHADOWS is defined

vec3 getTorchLight(float blockLight) {
    float b = pow(blockLight, 3.0) * 1.5 + pow(blockLight, 8.0) * 1.6;
    return TORCH_COLOR * b * TORCH_BRIGHTNESS;
}

#if OLD_HALLS > 0 && !defined NETHER && !defined END
// Old Halls: the dark comes from cutting the soft fill and sky light, not the firelight. Block light stays warm and
// nearly as strong as usual out to about five blocks from a lamp (level 10), then falls off quickly into the dark.
float hallReach(float blockLight) { return smoothstep(0.40, 0.72, blockLight); }
const vec3 HALL_FIRE = vec3(1.40, 0.84, 0.40);   // orange on stone; about as bright as white (luminance 0.93)
#endif

// Indoor Ambient: rooms, vaults and caves out of reach of the sky were near black (the block light curve above is steep:
// light 3 gives 1% of full, so the walls a few blocks from a candle vanished). A soft floor of light, and a longer tail on
// block light so a few candles or a torch reach the walls and corners; both fade out as sky light comes in (sky light 1
// = under the open sky: outdoor nights are unchanged). Not part of the firelight flicker: it stands for light bounced
// round the room. Shared by terrain (computeLighting) and water (composite's waterMinLight).
// v1.8.5 r2 (Sid: dark rooms "still too dark"): the tail was linear and small (light 5 went from 0.05 to 0.08), the floor
// 0.028, and it faded out with any sky light at all, so a room with a window or an open door got almost nothing at
// night. Now the tail bulges in the middle of the range (it adds most at light 3-8, little right beside a light), the
// floor is a little higher, and "enclosed" falls off with sky light squared, so a room a few blocks in from a window
// counts as mostly indoors. At the default (1.5): an unlit wall ~0.05 (was 0.028), light 3 about 0.13 (was 0.04),
// light 5 about 0.24 (was 0.11), light 10 about 0.74 (was 0.53); right beside a torch +10%.
vec3 indoorLight(float skyLight, float blockLight) {
#if defined NETHER || defined END
    return vec3(0.0);
#else
    if (INDOOR_AMBIENT <= 0.0) return vec3(0.0);
    float enclosed = clamp(1.0 - skyLight * skyLight * 1.07, 0.0, 1.0);   // (full sky light reaches only ~0.968 here)
    float bl = blockLight;
    float tail = bl * 0.10 + bl * bl * (1.0 - bl) * 0.9;
    return (vec3(1.0, 0.98, 0.95) * 0.034 + TORCH_COLOR * tail * TORCH_BRIGHTNESS) * (enclosed * INDOOR_AMBIENT);
#endif
}

#ifdef FIRELIGHT_FLICKER
// Firelight: light from torches, lanterns, campfires and hearths flickers gently. A slow, smooth noise in time that
// all fires share, plus a softer one that drifts across the room (about 6 blocks across), so a room breathes instead
// of strobing. About 1 on average. Faded out past ~48 blocks (no flicker on far land, nothing to work out there).
// worldPos: absolute world position.
float fireFlicker(vec3 worldPos, float dist) {
    float t = frameTimeCounter;
    float allFires = valueNoise(vec2(t * 1.4, 3.7)) * 0.65 + valueNoise(vec2(t * 3.1, 9.1)) * 0.35;
    float drift = valueNoise(worldPos.xz * 0.16 + worldPos.y * 0.09 + vec2(t * 1.1, -t * 0.7));
    float f = (allFires - 0.5) * 0.24 + (drift - 0.5) * 0.12;
    return 1.0 + f * FIRELIGHT_STRENGTH * (1.0 - smoothstep(32.0, 48.0, dist));
}
#endif

#ifdef WARM_POOLS
// How far under ground a surface is, from its sky light: 1 with none, 0 from sky light ~7 up (so outdoors, day or
// night, and rooms with a window are as before).
float underGround(float skyLight) {
    float u = 1.0 - smoothstep(0.02, 0.45, skyLight);
    #ifdef NETHER
    u *= 0.6;
    #endif
#ifdef END
    u = 0.0;
#endif
    return u * WARM_POOLS_STRENGTH;
}
#endif

#ifdef TWINKLE_LIGHTS
// Christmas lights: lanterns, sea lanterns, glowstone, shroomlights, lamps, candles, end rods and copper bulbs
// (ID_TWINKLE) twinkle softly at night, each at its own pace and phase (from a hash of its block), so a string of them
// never pulses together. A smooth noise in time, one beat every ~1.5-3 s, plus a slower swell: their own glow goes
// between about 0.65x and 1.35x, never strobing. By night they also glow a little brighter, more so far away
// (1.15x near, up to 1.5x from ~100 blocks), so the bloom picks them out and a village reads as lit up from a hill.
// Only the light itself twinkles (its glow, and the block light on its own faces): the light it casts around it is
// block light, which Firelight Flicker owns.
// v1.8.5 (Sid: "the blocks glitch for some reason with the light", in a candle- and end-rod-lit vault):
// - Only lights out under the sky twinkle (the festive village-at-night look). Underground and indoors every candle and
//   end rod pulsed out of step with the next, only at night, which read as the lights glitching.
// - The block is found from the face's real (flat) normal. It used the normal after Generated Normals' bumps, which
//   tilts up to ~60 degrees, so texels near the edge of a sea lantern, glowstone or lamp hashed into the block beside it
//   and twinkled out of step with the rest of the face: a speckled flickering rim, several pixels wide up close.
// pPos: position relative to the player (playerPos). worldNormal: this face's normal (only its side is used).
// skyLight: lightmap 0..1.
float lightTwinkle(vec3 pPos, vec3 worldNormal, float dist, float skyLight) {
#if defined NETHER || defined END
    return 1.0;
#else
    // flat face normal from the position's screen derivatives (taken before any early return; id is flat per triangle,
    // so a pixel quad never straddles two kinds of block), turned to the side the shading normal is on
    vec3 fN = cross(dFdx(pPos), dFdy(pPos));
    fN = dot(fN, fN) > 1e-14 ? normalize(fN) : worldNormal;
    if (dot(fN, worldNormal) < 0.0) fN = -fN;
    float night = getNightFactor(getSunHeight()) * smoothstep(0.45, 0.85, skyLight);
    if (night <= 0.001) return 1.0;
    vec3 worldPos = pPos + cameraPosition;
    float h = hash13(floor(worldPos - fN * 0.02) + 0.5);
    float t = frameTimeCounter * (0.35 + 0.35 * h) + h * 61.0;            // its own speed and phase
    float n = valueNoise(vec2(t, h * 37.0)) * 0.7 + (0.5 + 0.5 * sin(t * 1.7 + h * 6.2832)) * 0.3;
    float twinkle = 1.0 + (n - 0.5) * 0.7 * TWINKLE_STRENGTH;
    float festive = 1.15 + 0.35 * smoothstep(24.0, 96.0, dist);   // a slight bloom boost, more far away
    return max(mix(1.0, twinkle * festive, night), 0.0);
#endif
}
#endif

// albedo: linear colour. lm: (block light, sky light) in 0..1. snowOver: 0..1, how much of this spot is under settled
// snow (Snow Cover): snow on leaves is lit like a snow block, not like light passing through a leaf.
vec3 computeLighting(vec3 albedo, vec3 playerPos, vec3 worldNormal, vec3 viewNormal, vec2 lm, int id, bool hasNormal,
                     float snowOver) {
    vec3 lightDir = normalize(shadowLightPosition);
    float skyLight = lm.y;

#if OLD_HALLS > 0 && !defined NETHER && !defined END
    float hall = hallAmount();
#endif

    bool foliage = id == ID_PLANT || id == ID_PLANT_TOP || id == ID_LEAVES;

    float NdotL = hasNormal ? dot(viewNormal, lightDir) : 0.6;
    float diffuse;
    if (foliage) {
        // leaves and grass let some light through (snow lying on them doesn't)
        diffuse = mix(0.45 + 0.4 * max(NdotL, 0.0), max(NdotL, 0.0), snowOver);
    } else {
        diffuse = max(NdotL, 0.0);
    }

    vec3 direct = vec3(0.0);
#if !defined NETHER && !defined END
    bool sunHere = diffuse > 0.001;
#if OLD_HALLS > 0 && !defined END
    if (hall > 0.0 && skyLight < 0.03) sunHere = false;   // no sun down here: don't pay for its shadows
#endif
    if (sunHere) {
        float shadow = 1.0;
    #ifndef NO_SHADOWS
        vec3 biasNormal = foliage ? mat3(gbufferModelViewInverse) * lightDir : worldNormal;
        shadow = getShadow(playerPos, biasNormal, ign(gl_FragCoord.xy));
    #endif
        // stop sunlight leaking into caves beyond the shadow map
        shadow *= smoothstep(0.02, 0.25, skyLight);
        direct = getDirectLightColor() * diffuse * shadow;
        float gk = groveK();
        if (gk > 0.0 && foliage) {
            // sun shining through leaves, brightest looking toward it
            float through = pow(max(dot(normalize(playerPos), mat3(gbufferModelViewInverse) * lightDir), 0.0), 10.0);
            direct *= mix(vec3(1.0), vec3(0.94, 1.10, 0.74) * (0.74 + 0.80 * through), gk);
        } else if (gk > 0.0) {
            // faces and edges that only just catch a low sun take more of its gold
            direct *= mix(1.0, inversesqrt(max(diffuse, 0.12)), 0.45 * smoothstep(0.10, 0.45, gk) * (1.0 - groveHigh(getSunHeight())));
        }
    }
#endif

    vec3 ambient = getAmbientColor();
#if defined NETHER || defined END
    vec3 skyAmbient = ambient;
#else
    float upFacing = hasNormal ? worldNormal.y * 0.5 + 0.5 : 0.75;
    vec3 skyAmbient = ambient * (skyLight * skyLight) * (0.65 + 0.35 * upFacing);
#endif

    vec3 torch = getTorchLight(lm.x);
#if GOLDEN_GROVE > 0 && !defined NETHER && !defined END
    // Golden Grove: near leaves, vines and grass stay green (by their id, or by a clearly green colour: vines, moss,
    // grass blocks), fading out from 40 to 100 blocks so far trees in the haze stay golden; nothing at night
    float greenW = 0.0;
    float groveL = groveK();
    if (groveL > 0.0) {
        float greenness = albedo.g / max(max(albedo.r, albedo.b), 0.001);
        greenW = (foliage ? smoothstep(0.80, 1.05, greenness) : smoothstep(1.10, 1.40, greenness))
               * (1.0 - smoothstep(40.0, 100.0, length(playerPos))) * smoothstep(0.10, 0.45, groveL);
    }
    torch *= mix(vec3(1.0), vec3(2.0, 1.55, 1.05), groveL * smoothstep(0.15, 0.65, lm.x) * (1.0 - greenW));   // fire warms the stone round it
    if (groveL > 0.0) {
        // and warm light off the sky lifts what stands in shade, stone more than greenery, so faces turned from the
        // sun stay readable; roofed places (little sky light) stay dark
        float shade = 1.0 - clamp(luminance(direct) / max(luminance(getDirectLightColor()), 0.001), 0.0, 1.0);
        float greenish = foliage ? 1.0 : smoothstep(1.10, 1.40, albedo.g / max(max(albedo.r, albedo.b), 0.001));
        vec3 bounce = mix(vec3(1.72, 1.52, 1.27), vec3(1.34, 1.28, 1.12), greenish);
        skyAmbient *= mix(vec3(1.0), bounce, shade * smoothstep(0.10, 0.45, groveL) * (1.0 - 0.6 * groveHigh(getSunHeight()))
                                             * smoothstep(0.30, 0.85, skyLight));
    }
#endif
#ifdef TWINKLE_LIGHTS
    float twinkle = 1.0;
    if (id == ID_TWINKLE) {
        twinkle = lightTwinkle(playerPos, worldNormal, length(playerPos), skyLight);
        torch *= twinkle;
    }
#endif
    vec3 minLight = vec3(0.005, 0.006, 0.008) + nightVision * vec3(0.25) + indoorLight(skyLight, lm.x);
    float warmth = 1.0;   // how warm and rich firelight makes what it lights
#ifdef WARM_POOLS
#ifdef TERRAIN
    // Warm pools under ground: deep orange close to a fire or lava, thinning to a soft, plain light that lets the
    // stone keep its own colour, and darker between the pools. Faces turned up catch more of it than sides and
    // undersides (the game's own face shading is off for this pack), which makes ledges and steps read.
    float under = min(underGround(skyLight), 1.0);
    if (under > 0.0) {
        float near = smoothstep(0.50, 0.97, lm.x);
        vec3 tint = mix(vec3(0.82, 1.14, 1.95), vec3(1.05, 0.93, 0.77), near);
        torch *= mix(vec3(1.0), tint * mix(0.52, 1.20, smoothstep(0.52, 0.97, lm.x)), under);
        warmth = mix(1.0, near, under);
        float face = 1.0;
        if (hasNormal && id != ID_EMISSIVE && id != ID_FIRE && id != ID_TWINKLE && id != ID_LAVA && !foliage) {
            face = 0.86 + 0.28 * max(worldNormal.y, 0.0) - 0.20 * max(-worldNormal.y, 0.0) - 0.14 * abs(worldNormal.x);
            face = mix(1.0, face, under);
        }
        torch *= face;
        // the soft fill of rooms and caves: much less, shaded by face too (night vision and the darkest floor not)
        vec3 fill = indoorLight(skyLight, lm.x);
        minLight += fill * (mix(1.0, 0.64 * face, under) - 1.0);
    }
#endif
#ifdef ENTITIES
    // creatures under ground keep their light, with a little shape so they stand out from the stone
    float underE = min(underGround(skyLight), 1.0);
    if (underE > 0.0 && hasNormal) torch *= mix(1.0, 0.96 + 0.20 * max(worldNormal.y, 0.0) - 0.12 * max(-worldNormal.y, 0.0) - 0.10 * abs(worldNormal.x), underE);
#endif
#endif

#if OLD_HALLS > 0 && !defined NETHER && !defined END
    vec3 hallN = hasNormal ? normalize(worldNormal) : vec3(0.0, 1.0, 0.0);
    float hallWarm = 0.0;
    if (hall > 0.0) {
        float ceilW = hasNormal ? smoothstep(-0.10, -0.75, hallN.y) : 0.0;
        float enclosedH = clamp(1.0 - skyLight * skyLight * 1.07, 0.0, 1.0);
        // what the lamps give here without this mood: the torch light and the block-light part of the soft fill
        float offBlock = luminance(torch + max(minLight - vec3(0.005, 0.006, 0.008) - nightVision * 0.25, 0.0));
        // deep blue-black where no lamp reaches: the sky and the bounced fill are cut, with just enough left to see by
        skyAmbient *= mix(vec3(1.0), vec3(0.50, 0.62, 0.90) * mix(0.60, 0.38, ceilW), hall);
        vec3 baseFloor = vec3(0.008, 0.011, 0.020) * mix(1.0, 0.55, ceilW);
        vec3 hallMin = nightVision * vec3(0.25) + baseFloor
                     + vec3(0.006, 0.009, 0.016) * (enclosedH * mix(1.0, 0.50, ceilW));
    #ifdef ENTITIES
        hallMin += vec3(0.030, 0.038, 0.050);
    #endif
        minLight = mix(minLight, hallMin, hall);
        hallWarm = smoothstep(0.60, 0.93, lm.x);
        offBlock /= 1.0 + 0.6 * max(offBlock - 1.0, 0.0);   // right beside a lamp it saturates rather than glares
        vec3 hallTorch = HALL_FIRE * (offBlock * hallReach(lm.x));
        torch = mix(torch, hallTorch, hall);
        warmth = mix(warmth, 0.6, hall);
    }
#endif

#ifdef FIRELIGHT_FLICKER
    vec3 lit = albedo * (direct + skyAmbient + minLight);
    if (lm.x > 0.02) {
        float fireDist = length(playerPos);
    #ifdef TWINKLE_LIGHTS
        if (id != ID_TWINKLE)   // a twinkling light's own faces twinkle instead (above), so the two don't beat
    #endif
        {
            float flk = fireFlicker(playerPos + cameraPosition, fireDist);
    #if OLD_HALLS > 0 && !defined NETHER && !defined END
            if (hall > 0.0) {
                // Two slow sines for gentle, non-strobing flicker (strongest in warm pools near real fires)
                vec3 wpF = playerPos + cameraPosition;
                float phF = dot(wpF.xz, vec2(0.11, 0.09)) + wpF.y * 0.06;
                float tF = mod(frameTimeCounter, 3600.0);
                float flkWeight = (0.25 + 0.75 * hallWarm) * (1.0 - smoothstep(32.0, 48.0, fireDist));
                float hallFlk = 1.0 + (0.065 * sin(tF * 1.15 + phF) + 0.040 * sin(tF * 1.87 - phF * 0.7 + 1.3)) * flkWeight;
                flk = mix(flk, hallFlk, hall);
            }
    #endif
            torch *= flk;
        }
        // what the fire lights looks a little warmer and richer: warm colours glow, cold ones dull slightly
        float warm = smoothstep(0.35, 0.9, lm.x) * 0.5 * FIRELIGHT_STRENGTH * warmth;
        vec3 warmAlbedo = max(mix(vec3(luminance(albedo)), albedo, 1.0 + 0.25 * warm) * mix(vec3(1.0), vec3(1.06, 1.0, 0.90), warm), 0.0);
        lit += warmAlbedo * torch;
    }
#else
    #if OLD_HALLS > 0 && !defined NETHER && !defined END
    if (hall > 0.0 && lm.x > 0.02) {
        #ifdef TWINKLE_LIGHTS
        if (id != ID_TWINKLE)
        #endif
        {
            float fireDist = length(playerPos);
            vec3 wpF = playerPos + cameraPosition;
            float phF = dot(wpF.xz, vec2(0.11, 0.09)) + wpF.y * 0.06;
            float tF = mod(frameTimeCounter, 3600.0);
            float flkWeight = (0.25 + 0.75 * hallWarm) * (1.0 - smoothstep(32.0, 48.0, fireDist));
            float hallFlk = 1.0 + (0.065 * sin(tF * 1.15 + phF) + 0.040 * sin(tF * 1.87 - phF * 0.7 + 1.3)) * flkWeight;
            torch *= mix(1.0, hallFlk, hall);
        }
    }
    #endif
    vec3 lit = albedo * (direct + skyAmbient + torch + minLight);
#endif
#if GOLDEN_GROVE > 0 && !defined NETHER && !defined END
    if (greenW > 0.0) {
        // take the gold back out of the green things, at the same brightness; a gold rim stays where the sun shines through
        float rim = pow(max(dot(normalize(playerPos), mat3(gbufferModelViewInverse) * lightDir), 0.0), 10.0)
                  * smoothstep(0.0, 0.2, luminance(direct));
        vec3 green = lit * vec3(0.58, 1.06, 1.00);
        green *= luminance(lit) / max(luminance(green), 1e-6);
        lit = mix(lit, green, greenW * (1.0 - 0.75 * rim));
    }
#endif

#if OLD_HALLS > 0 && !defined NETHER && !defined END
    // (taken here, just before their use, so they don't take up room through the whole function)
    vec3 hallDpx = vec3(0.0), hallDpy = vec3(0.0);
    float hallDlx = 0.0, hallDly = 0.0;
    if (hall > 0.0) {
        hallDpx = dFdx(playerPos);
        hallDpy = dFdy(playerPos);
        hallDlx = dFdx(lm.x);
        hallDly = dFdy(lm.x);
    }
    if (hall > 0.0 && hasNormal && !foliage
        && id != ID_EMISSIVE && id != ID_FIRE && id != ID_TWINKLE && id != ID_LAVA) {
        float viewDist = length(playerPos);
        vec3 Vw = viewDist > 1e-4 ? (-playerPos / viewDist) : vec3(0.0, 1.0, 0.0);
        float NdotV = clamp(dot(hallN, Vw), 0.0, 1.0);
    #ifdef ENTITIES
        // Soft rim so figures stay legible against dark corners at distance
        float rim = pow(1.0 - NdotV, 2.5);
        float dimMask = 1.0 - smoothstep(0.08, 0.45, luminance(direct + torch));
        lit += (vec3(0.008, 0.012, 0.019) + albedo * vec3(0.055, 0.075, 0.105)) * rim * (0.45 + 0.55 * dimMask) * hall;
    #endif
        // highlights are for gold and damp floors only: find out who needs them before doing the sums
        if (viewDist < 48.0) {
            float goldMask = smoothstep(0.08, 0.24, albedo.r)
                           * smoothstep(0.03, 0.12, albedo.g)
                           * smoothstep(0.28, 0.62, albedo.g / max(albedo.r, 1e-4))
                           * (1.0 - smoothstep(0.88, 1.05, albedo.g / max(albedo.r, 1e-4)))
                           * (1.0 - smoothstep(0.10, 0.26, albedo.b / max(albedo.g, 1e-4)));
            if (lm.x <= 0.06) goldMask = 0.0;
            float wetFloor = 0.0;
    #ifdef TERRAIN
            // damp patches on up-facing grey stone
            if (hallN.y > 0.75) {
                float maxC = max(albedo.r, max(albedo.g, albedo.b));
                float minC = min(albedo.r, min(albedo.g, albedo.b));
                float stoneMask = (1.0 - smoothstep(0.18, 0.38, (maxC - minC) / max(maxC, 1e-4)))
                                * smoothstep(0.012, 0.055, maxC)
                                * (1.0 - smoothstep(0.55, 0.80, maxC));
                if (stoneMask > 0.001) {
                    vec3 wpS = playerPos + cameraPosition;
                    float d1 = valueNoise(wpS.xz * 0.23 + vec2(wpS.y * 0.13, -wpS.y * 0.09));
                    wetFloor = stoneMask * smoothstep(0.36, 0.66, d1);
                }
            }
    #endif
            if (goldMask > 0.001 || wetFloor > 0.001) {
                // the firelight's direction on this surface, from the block-light gradient
                vec3 gNraw = cross(hallDpx, hallDpy);
                float gLen2 = dot(gNraw, gNraw);
                vec3 gN = gLen2 > 1e-12 ? gNraw * inversesqrt(gLen2) : hallN;
                if (dot(gN, hallN) < 0.0) gN = -gN;
                vec3 lGrad = cross(hallDpy, gN) * hallDlx + cross(gN, hallDpx) * hallDly;
                float gl = length(lGrad);
                vec3 tangDir = gl > 1e-8 ? lGrad / gl : vec3(0.0);
                float hasGrad = smoothstep(0.002, 0.025, gl / max(sqrt(gLen2), 1e-6));

                // Fallback light vector leans across the surface opposite the view so damp floors catch grazing sheen
                vec3 reflBias = normalize(vec3(-Vw.x, 0.52, -Vw.z) + vec3(0.0, 1e-4, 0.0));
                vec3 Lfire = normalize(mix(reflBias, normalize(gN * 0.48 + tangDir * 0.88), hasGrad));
                float NdotH = max(dot(hallN, normalize(Lfire + Vw)), 0.0);
                float fres = 0.04 + 0.96 * pow(1.0 - NdotV, 4.0);
                float specFade = (1.0 - smoothstep(32.0, 48.0, viewDist)) * hall;

                if (goldMask > 0.001) {
                    vec3 goldSpec = vec3(1.0, 0.80, 0.34) * (pow(NdotH, 24.0) * 0.95 + pow(NdotH, 7.0) * 0.28)
                                  * (0.45 + 0.55 * fres) * goldMask * 1.45;
                    lit += torch * goldSpec * specFade;
                }
                if (wetFloor > 0.001) {
                    // damp stone: darker, with a grazing sheen that catches the room and the fires
                    lit *= 1.0 - wetFloor * 0.34 * specFade;
                    float graze = pow(1.0 - NdotV, 3.0);
                    float wetLobe = pow(NdotH, 10.0) * 0.32 + pow(NdotH, 28.0) * 0.72;
                    vec3 envSheen = vec3(0.050, 0.072, 0.115) * (0.35 + 0.65 * lm.x) * graze;
                    vec3 fireSheen = torch * vec3(1.12, 0.94, 0.78) * (0.22 * graze + wetLobe * (0.08 + 1.15 * fres));
                    lit += (envSheen + fireSheen) * wetFloor * specFade;
                }
            }
        }
    }
#endif

#ifdef LAVA_GLOW
    if (id == ID_EMISSIVE || id == ID_FIRE || id == ID_TWINKLE) {
#else
    if (id == ID_EMISSIVE || id == ID_FIRE || id == ID_TWINKLE || id == ID_LAVA) {
#endif
        // torches, lanterns, glowstone... glow a little on their own (lava with Hot Lava: lib/lava.glsl)
        float glow = smoothstep(0.35, 0.9, luminance(albedo) * 2.0) * 3.0;
    #ifdef TWINKLE_LIGHTS
        glow *= twinkle;
    #endif
        vec3 origLit = lit + albedo * glow;
    #if OLD_HALLS > 0 && !defined NETHER && !defined END
        if (hall > 0.0 && id != ID_LAVA) {
            // Flames keep their blaze (capped short of white). Glowing blocks keep their texture and burn warm here:
            // pale ones (froglights, sea lanterns) a deep amber, yellow ones a bright warm yellow
            vec3 warmGlow = albedo * vec3(2.0, 1.35, 0.70);
            vec3 amber = vec3(1.0, 0.46, 0.12) * (0.18 + 0.50 * luminance(albedo));
            vec3 emCol = mix(warmGlow, amber, smoothstep(0.12, 0.36, albedo.b));
        #ifdef TWINKLE_LIGHTS
            emCol *= mix(1.0, twinkle, 0.5);
        #endif
            if (id == ID_FIRE) emCol = min(origLit, albedo * vec3(2.6, 2.2, 1.5));
            lit = mix(origLit, emCol, hall);
        } else
    #endif
        {
            lit = origLit;
        }
    }
    return lit;
}

vec3 computeLighting(vec3 albedo, vec3 playerPos, vec3 worldNormal, vec3 viewNormal, vec2 lm, int id, bool hasNormal) {
    return computeLighting(albedo, playerPos, worldNormal, viewNormal, lm, id, hasNormal, 0.0);
}
