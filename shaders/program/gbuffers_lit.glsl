// Shared by terrain, entities, block entities, hand and particles.
// Options: TERRAIN, ENTITIES, HAND (implies NO_SHADOWS), NO_NORMAL
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#if defined TERRAIN && defined VERTEX && defined REAL_WAVES
// kelp and seagrass stay under the Realistic Waves surface instead of poking out of a trough
#define RW_SAMPLE_FIELD
#define RW_FAR_ONLY
#include "/lib/realwaves.glsl"
#endif

#ifdef HAND
    #define NO_SHADOWS
#endif

#ifdef VERTEX

#ifdef TERRAIN
in vec4 mc_Entity;
in vec2 mc_midTexCoord;
#include "/lib/waving.glsl"
#endif

out vec2 texcoord;
out vec2 lmcoord;
out vec4 glcolor;
out vec3 playerPos;
out vec3 worldNormal;
out vec3 viewNormal;
flat out int blockId;
#ifdef TERRAIN
out vec4 tileBounds;   // xy = this block texture's corner in the atlas, zw = its size (same at every corner of a face)
#endif
#if defined TERRAIN && defined SNOW_COVER
out vec3 snowPos;      // where this spot sits when the leaves aren't swaying (snow cover stays put on swaying leaves)
#endif

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
#ifdef TERRAIN
    vec2 tileHalf = texcoord - mc_midTexCoord;
    tileBounds = vec4(min(texcoord, mc_midTexCoord - tileHalf), abs(tileHalf) * 2.0);
#endif
    lmcoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    lmcoord = clamp(lmcoord * 33.05 / 32.0 - 1.05 / 32.0, 0.0, 1.0);
    glcolor = gl_Color;

    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    playerPos = (gbufferModelViewInverse * viewPos).xyz;

#ifdef TERRAIN
    blockId = int(mc_Entity.x + 0.5);
    vec3 restPos = playerPos;   // before swaying: the plant's real block (used to keep water plants under the waves)
    #ifdef SNOW_COVER
    snowPos = restPos;
    #endif
    #ifdef WAVING_PLANTS
    bool isTop = gl_MultiTexCoord0.t < mc_midTexCoord.t;
    vec3 wave = getWaveOffset(playerPos + cameraPosition, blockId, isTop);
    if (wave != vec3(0.0)) {
        playerPos += wave;
        viewPos = gbufferModelView * vec4(playerPos, 1.0);
    }
    #endif
    #ifdef REAL_WAVES
    // kelp and seagrass: only the TOP of each plant block bends down under a passing trough, never below the
    // block's own bottom (it used to fold through itself and flicker), and only where the drawn sea has waves
    if (blockId == ID_WATER_PLANT && gl_MultiTexCoord0.t < mc_midTexCoord.t) {
        // kelp that fills the top block of the sea is a full block tall, the water only 0.89: its tips stood out of the calm
        // sea past the waves as green specks
        float tip = restPos.y + cameraPosition.y;
        if (abs(tip - 62.95) < 0.12) {
            playerPos.y -= tip - 62.70;
            viewPos = gbufferModelView * vec4(playerPos, 1.0);
        }
        float d = length(restPos.xz);
        if (d < WAVE_RANGE) {
            float fade = smoothstep(WAVE_RANGE, WAVE_RANGE * 0.7, d);   // same fade as the water surface
            float limit = mix(1e4, rw_keep_under(restPos).y, fade);     // from the unswayed position: no snapping between columns
            float bottom = floor(restPos.y + cameraPosition.y - 0.01) - cameraPosition.y + 0.2;
            playerPos.y = max(min(playerPos.y, limit), bottom);
            viewPos = gbufferModelView * vec4(playerPos, 1.0);
        }
    }
    #endif
#else
    blockId = 0;
#endif

    vec3 vn = gl_NormalMatrix * gl_Normal;
    viewNormal = dot(vn, vn) > 1e-8 ? normalize(vn) : vec3(0.0, 0.0, 1.0);
    worldNormal = mat3(gbufferModelViewInverse) * viewNormal;

    gl_Position = gl_ProjectionMatrix * viewPos;
}

#endif

#ifdef FRAGMENT

uniform sampler2D gtexture;
#ifdef ENTITIES
uniform vec4 entityColor;
#endif

in vec2 texcoord;
in vec2 lmcoord;
in vec4 glcolor;
in vec3 playerPos;
in vec3 worldNormal;
in vec3 viewNormal;
flat in int blockId;
#ifdef TERRAIN
in vec4 tileBounds;
uniform ivec2 atlasSize;
#endif
#if defined TERRAIN && defined SNOW_COVER
in vec3 snowPos;
#endif

#include "/lib/sky.glsl"
#ifndef NO_SHADOWS
#include "/lib/shadows.glsl"
#endif
#include "/lib/lighting.glsl"
#if defined TERRAIN && defined LAVA_GLOW
#include "/lib/lava.glsl"
#endif
#if defined TERRAIN && (defined ICE_SHINE || defined SNOW_COVER)
#include "/lib/winter.glsl"
#endif

#if defined TERRAIN && defined HAS_HEAT
/* RENDERTARGETS: 0,2 */
layout(location = 0) out vec4 outColor;
layout(location = 1) out vec4 outExtra;   // colortex2 b: heat of lava and fire, g: its distance/64 times b (water writes r and g later, with b = 0)
#else
/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;
#endif

void main() {
#if defined TERRAIN && defined HAS_HEAT
    outExtra = vec4(0.0);
#endif
    vec4 albedo = texture(gtexture, texcoord) * glcolor;
#ifdef ENTITIES
    albedo.rgb = mix(albedo.rgb, entityColor.rgb, entityColor.a);
#endif
    if (albedo.a < 0.1) discard;

#if defined ENTITIES || defined HAND
    // enchantment shimmer: part of the armour's and item's own drawing in 26.3; Iris hands it over (mc_hasGlint, mc_sampleGlint)
    vec3 shimmer = vec3(0.0);
    if (mc_hasGlint()) {
        shimmer = mc_sampleGlint();
        shimmer *= shimmer;   // as vanilla adds it
        albedo.rgb = min(albedo.rgb + shimmer, vec3(1.0));
    }
#endif
    albedo.rgb = toLinear(albedo.rgb);

#ifdef NO_NORMAL
    bool hasNormal = false;
#else
    bool hasNormal = true;
#endif
    vec3 n = gl_FrontFacing ? viewNormal : -viewNormal;
    vec3 wn = mat3(gbufferModelViewInverse) * n;
    vec3 geoWn = wn;   // the face's own normal, before any texture bumps
    float snowOver = 0.0;

#ifdef TERRAIN
    // where we are inside this block's texture (0..1), and how many texels it has
    vec2 tileSize = max(tileBounds.zw, vec2(1e-6));
    vec2 tilePx = max(tileSize * vec2(atlasSize), vec2(1.0));
    vec2 local = clamp((texcoord - tileBounds.xy) / tileSize, 0.0, 1.0);
    float dist = length(playerPos);
    float coat = 1.0;
    #ifdef COATED_TEXTURES
    // a faint, texel-locked grain: lighter and darker specks, strongest up close
    float grain = hash12(floor(local * tilePx) + floor(tileBounds.xy * 4096.0));
    coat = 1.0 + (grain - 0.5) * 0.10 * (1.0 - smoothstep(24.0, 64.0, dist));
    albedo.rgb *= coat;
    #endif
    #ifdef GENERATED_NORMALS
    // bumps from the texture's own brightness (darker texels = lower), sampled inside the same tile so
    // neighbouring atlas textures never bleed in. Derivatives are taken before any branching.
    vec3 dpx = dFdx(playerPos), dpy = dFdy(playerPos);
    vec2 dux = dFdx(texcoord), duy = dFdy(texcoord);
    float fade = (1.0 - smoothstep(20.0, 40.0, dist)) * GEN_NORMAL_STRENGTH;
    if (fade > 0.001 && blockId != ID_WATER) {
        vec2 texStep = 1.0 / tilePx;
        float h0 = luminance(textureLod(gtexture, tileBounds.xy + local * tileSize, 0.0).rgb);
        float hx = luminance(textureLod(gtexture, tileBounds.xy + fract(local + vec2(texStep.x, 0.0)) * tileSize, 0.0).rgb);
        float hy = luminance(textureLod(gtexture, tileBounds.xy + fract(local + vec2(0.0, texStep.y)) * tileSize, 0.0).rgb);
        vec2 grad = vec2(hx - h0, hy - h0) * 1.6 * fade;
        // tangent frame from screen-space derivatives (no tangent attribute needed)
        vec3 N = normalize(wn);
        vec3 c1 = cross(dpy, N), c2 = cross(N, dpx);
        vec3 T = c1 * dux.x + c2 * duy.x;
        vec3 B = c1 * dux.y + c2 * duy.y;
        float invMax = inversesqrt(max(max(dot(T, T), dot(B, B)), 1e-12));
        vec3 bumped = normalize(N - (T * invMax) * grad.x - (B * invMax) * grad.y);
        if (all(equal(bumped, bumped))) {   // NaN guard
            wn = bumped;
            n = mat3(gbufferModelView) * wn;
        }
    }
    #endif
    #if defined SNOW_COVER && !defined NETHER && !defined END
    // snow settled on the tops of leaves, logs, fences, walls and roofs (lib/winter.glsl): the snow texture's colour
    // and speckle, smooth like a snow block (the bumps of what's under it are buried), and the same ambient occlusion
    // as the block (glcolor; tinted leaves and grass can't tell their tint from it, and their tops are open anyway)
    if (hearthCold > 0.92) {
        vec3 wpS = snowPos + cameraPosition;   // unswayed, so the snow doesn't slide over swaying leaves
        snowOver = snowCover(wpS, geoWn, lmcoord, dist, blockId);
        if (snowOver > 0.0) {
            float ao = (max(max(glcolor.r, glcolor.g), glcolor.b) - min(min(glcolor.r, glcolor.g), glcolor.b) < 0.02) ? glcolor.g : 1.0;
            albedo.rgb = mix(albedo.rgb, toLinear(vec3(ao)) * snowCoverColor(wpS, geoWn) * coat, snowOver);
            wn = normalize(mix(wn, geoWn, snowOver));
            n = mat3(gbufferModelView) * wn;
        }
    }
    #endif
#endif

    vec3 lit = computeLighting(albedo.rgb, playerPos, wn, n, lmcoord, blockId, hasNormal, snowOver);
#ifdef TERRAIN
    #ifdef LAVA_GLOW
    float pixelBlocks = max(length(dFdx(playerPos)), length(dFdy(playerPos)));
    if (blockId == ID_LAVA) {
        lit = lavaSurface(playerPos + cameraPosition, geoWn, pixelBlocks, albedo.rgb, frameTimeCounter);
        // where the sky reaches it the eye has closed down, so it glows harder, its crust never black (a lone block of
        // lava by day would look dead)
        float open = smoothstep(0.25, 0.85, lmcoord.y);
        lit = max(lit, LAVA_AVG_POOL * 1.3 * open) * mix(1.0, 1.8, open);
    }
    #endif
    #ifdef WARM_POOLS
    // old stone under ground: deeper corners, from the block's own ambient occlusion (tinted blocks can't tell it from
    // their tint, and lights keep their glow)
    if (blockId != ID_LAVA && blockId != ID_EMISSIVE && blockId != ID_FIRE && blockId != ID_TWINKLE
        && max(max(glcolor.r, glcolor.g), glcolor.b) - min(min(glcolor.r, glcolor.g), glcolor.b) < 0.02)
        lit *= mix(1.0, glcolor.g, 0.55 * underGround(lmcoord.y));
    #endif
    #if OLD_HALLS > 0 && !defined NETHER && !defined END
    {
        float hall = hallAmount();
        if (hall > 0.0 && blockId != ID_LAVA && blockId != ID_EMISSIVE && blockId != ID_FIRE && blockId != ID_TWINKLE) {
            bool neutralTint = max(max(glcolor.r, glcolor.g), glcolor.b) - min(min(glcolor.r, glcolor.g), glcolor.b) < 0.02;
            float corner = neutralTint ? clamp((1.0 - glcolor.g) * 2.1, 0.0, 1.0) : 0.0;
            float ceilW = smoothstep(-0.10, -0.70, geoWn.y);
            float shade = clamp(max(corner, ceilW * 0.85), 0.0, 1.0) * hall;
            shade *= 1.0 - smoothstep(0.45, 0.70, lmcoord.x);   // (not where a lamp reaches)
            // Push unlit corners and ceilings toward blue-black, keeping a soft floor
            lit *= mix(vec3(1.0), vec3(0.40, 0.52, 0.72), shade * 0.80);
            lit = max(lit, albedo.rgb * vec3(0.007, 0.011, 0.020) * hall);
        }
    }
    #endif
#endif
#if defined TERRAIN && defined ICE_SHINE
    if (blockId == ID_ICE) {
        // packed and blue ice (solid): glassy and frosty on top of the vanilla texture
        float iceFresnel;
        lit = iceShine(lit, mat3(gbufferModelView) * playerPos, n, playerPos + cameraPosition, lmcoord, iceFresnel);
    }
#endif
#if defined TERRAIN && defined HAS_HEAT
    // where it is hot, for composite (shimmer, haze, embers): lava, and fire and campfires a little less, near enough
    if (blockId == ID_LAVA || blockId == ID_FIRE) {
        float d = length(playerPos);
        float heat = blockId == ID_LAVA ? 1.0 - smoothstep(24.0, 60.0, d) : 0.85 * (1.0 - smoothstep(12.0, 36.0, d));
        if (heat > 0.025) outExtra = vec4(0.0, clamp(d / 64.0, 0.0, 1.0) * heat, heat, 1.0);
    }
#endif
#if defined ENTITIES || defined HAND
    lit += toLinear(shimmer) * 0.35;   // a little of it shows in the dark
#endif
    outColor = vec4(lit, albedo.a);
#ifdef TERRAIN
    if (blockId == ID_WATER_PLANT) outColor.a = 0.73;   // marks seagrass and kelp for composite: they go with the sea bed
#endif
}

#endif
