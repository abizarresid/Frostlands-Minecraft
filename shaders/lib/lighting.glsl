// Needs: sky.glsl, and shadows.glsl unless NO_SHADOWS is defined

vec3 getTorchLight(float blockLight) {
    float b = pow(blockLight, 3.0) * 1.5 + pow(blockLight, 8.0) * 1.6;
    return TORCH_COLOR * b * TORCH_BRIGHTNESS;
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
    vec3 minLight = vec3(0.005, 0.006, 0.008) + nightVision * vec3(0.25);

#ifdef FIRELIGHT_FLICKER
    vec3 lit = albedo * (direct + skyAmbient + minLight);
    if (lm.x > 0.02) {
        float fireDist = length(playerPos);
        torch *= fireFlicker(playerPos + cameraPosition, fireDist);
        // what the fire lights looks a little warmer and richer: warm colours glow, cold ones dull slightly
        float warm = smoothstep(0.35, 0.9, lm.x) * 0.5 * FIRELIGHT_STRENGTH;
        vec3 warmAlbedo = max(mix(vec3(luminance(albedo)), albedo, 1.0 + 0.25 * warm) * mix(vec3(1.0), vec3(1.06, 1.0, 0.90), warm), 0.0);
        lit += warmAlbedo * torch;
    }
#else
    vec3 lit = albedo * (direct + skyAmbient + torch + minLight);
#endif

#ifdef LAVA_GLOW
    if (id == ID_EMISSIVE) {
#else
    if (id == ID_EMISSIVE || id == ID_LAVA) {
#endif
        // torches, lanterns, glowstone... glow a little on their own
        lit += albedo * smoothstep(0.35, 0.9, luminance(albedo) * 2.0) * 3.0;
    }
#ifdef LAVA_GLOW
    if (id == ID_LAVA) {
        // lava glows hot: the whole surface gives off light, the bright yellow cracks much more, with a slow,
        // gentle pulse so it looks alive
        vec3 lw = playerPos + cameraPosition;
        float hot = smoothstep(0.25, 0.85, luminance(albedo) * 2.2);
        float pulse = 1.0 + 0.12 * sin(frameTimeCounter * 1.3 + lw.x * 0.31 + lw.z * 0.27);
        lit += albedo * (1.0 + 3.0 * hot) * pulse;
        lit += vec3(1.0, 0.45, 0.10) * hot * hot * 0.25 * pulse;   // a white-hot touch on the brightest cracks
    }
#endif
    return lit;
}

vec3 computeLighting(vec3 albedo, vec3 playerPos, vec3 worldNormal, vec3 viewNormal, vec2 lm, int id, bool hasNormal) {
    return computeLighting(albedo, playerPos, worldNormal, viewNormal, lm, id, hasNormal, 0.0);
}
