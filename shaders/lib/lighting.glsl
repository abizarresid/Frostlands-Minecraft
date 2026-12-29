// Needs: sky.glsl, and shadows.glsl unless NO_SHADOWS is defined

vec3 getTorchLight(float blockLight) {
    float b = pow(blockLight, 3.0) * 1.5 + pow(blockLight, 8.0) * 1.6;
    return TORCH_COLOR * b * TORCH_BRIGHTNESS;
}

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
    if (diffuse > 0.001) {
        float shadow = 1.0;
    #ifndef NO_SHADOWS
        vec3 biasNormal = foliage ? mat3(gbufferModelViewInverse) * lightDir : worldNormal;
        shadow = getShadow(playerPos, biasNormal, ign(gl_FragCoord.xy));
    #endif
        // stop sunlight leaking into caves beyond the shadow map
        shadow *= smoothstep(0.02, 0.25, skyLight);
        direct = getDirectLightColor() * diffuse * shadow;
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

#ifdef FIRELIGHT_FLICKER
    vec3 lit = albedo * (direct + skyAmbient + minLight);
    if (lm.x > 0.02) {
        float fireDist = length(playerPos);
    #ifdef TWINKLE_LIGHTS
        if (id != ID_TWINKLE)   // a twinkling light's own faces twinkle instead (above), so the two don't beat
    #endif
        torch *= fireFlicker(playerPos + cameraPosition, fireDist);
        // what the fire lights looks a little warmer and richer: warm colours glow, cold ones dull slightly
        float warm = smoothstep(0.35, 0.9, lm.x) * 0.5 * FIRELIGHT_STRENGTH * warmth;
        vec3 warmAlbedo = max(mix(vec3(luminance(albedo)), albedo, 1.0 + 0.25 * warm) * mix(vec3(1.0), vec3(1.06, 1.0, 0.90), warm), 0.0);
        lit += warmAlbedo * torch;
    }
#else
    vec3 lit = albedo * (direct + skyAmbient + torch + minLight);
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
        lit += albedo * glow;
    }
    return lit;
}

vec3 computeLighting(vec3 albedo, vec3 playerPos, vec3 worldNormal, vec3 viewNormal, vec2 lm, int id, bool hasNormal) {
    return computeLighting(albedo, playerPos, worldNormal, viewNormal, lm, id, hasNormal, 0.0);
}
