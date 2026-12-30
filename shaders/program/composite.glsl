// Water (refraction, depth colour, caustics, reflections, sun glint),
// underwater fog and atmospheric haze.
/*
const int colortex0Format = RGBA16F;
const int colortex1Format = RGBA16;
const bool colortex1Clear = true;
const vec4 colortex1ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
const int colortex6Format = RGBA16;     // the mist source at the foot of falls (every pixel written here; final blurs it)
const bool colortex6Clear = false;
const int colortex2Format = RGBA16;     // 16 bit: faint heat and its distance survive the mip levels
const bool colortex2Clear = true;
const vec4 colortex2ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
const int colortex3Format = R16F;        // texel (0,0): is Distant Horizons' far land on? (smoothed over time, composite1)
const bool colortex3Clear = false;
const int colortex5Format = R11F_G11F_B10F;   // light added in front of the scene (gbuffers_simple, ADDED_LIGHT)
const bool colortex5Clear = true;
const vec4 colortex5ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
*/
#include "/lib/settings.glsl"
// Per-style fog/mist/cloud scales (Classic = all identity)
#if LOOK_STYLE == 0
    #define LOOK_HAZE_MUL      1.0
    #define LOOK_HAZE_START    40.0
    #define LOOK_HAZE_TINT     vec3(1.0)
    #define LOOK_FOG_DESAT     0.0
    #define LOOK_MIST_MUL      1.0
    #define LOOK_MIST_TINT     vec3(1.0)
    #define LOOK_CLOUD_MUL     1.0
    #define LOOK_CLOUD_Y_LOW   125.0
    #define LOOK_CLOUD_Y_HIGH  200.0
    #define LOOK_FOREST_FOG    0.0
#elif LOOK_STYLE == 1
    // PNW Moody: clear near-field (0-56m), layered blue-slate ridge perspective,
    // patchy drifting mid-slope clouds (Y 95-170), and low Puget Sound marine layer
    #define LOOK_HAZE_MUL      0.85
    #define LOOK_HAZE_START    72.0
    #define LOOK_HAZE_TINT     vec3(0.86, 0.92, 1.00)
    #define LOOK_FOG_DESAT     0.12
    #define LOOK_MIST_MUL      0.80
    #define LOOK_MIST_TINT     vec3(0.92, 0.96, 1.02)
    #define LOOK_CLOUD_MUL     ((MOUNTAIN_CLOUDS < 0.0) ? 0.55 : MOUNTAIN_CLOUDS)   // (1.35 made a white wall when you stood in the band)
    #define LOOK_CLOUD_Y_LOW   95.0
    #define LOOK_CLOUD_Y_HIGH  170.0
    #define LOOK_FOREST_FOG    (((FOREST_FOG < 0.0) ? 0.30 : FOREST_FOG) * 0.42)
#elif LOOK_STYLE == 2
    // Clear Winter: long crisp visibility, light icy-blue haze, minimal mist & high clouds
    #define LOOK_HAZE_MUL      0.45
    #define LOOK_HAZE_START    75.0
    #define LOOK_HAZE_TINT     vec3(0.95, 0.99, 1.06)
    #define LOOK_FOG_DESAT     0.10
    #define LOOK_MIST_MUL      0.35
    #define LOOK_MIST_TINT     vec3(0.95, 0.98, 1.05)
    #define LOOK_CLOUD_MUL     ((MOUNTAIN_CLOUDS < 0.0) ? 0.40 : MOUNTAIN_CLOUDS)
    #define LOOK_CLOUD_Y_LOW   145.0
    #define LOOK_CLOUD_Y_HIGH  220.0
    #define LOOK_FOREST_FOG    (((FOREST_FOG < 0.0) ? 0.15 : FOREST_FOG) * 0.42)
#else
    // Dreamy (LOOK_STYLE == 3): crisp near-field, milky lavender-pink distance & low-area haze,
    // heavy luminous grey-lavender fog in snowy/overcast weather
    #define LOOK_HAZE_MUL      (0.42 + rainStrength * 1.1)     // crisp days, thick only in snow/rain (was 1.18: a white-out)
    #define LOOK_HAZE_START    96.0
    #define LOOK_HAZE_TINT     vec3(1.03, 0.97, 1.07)
    #define LOOK_FOG_DESAT     0.16
    #define LOOK_MIST_MUL      (0.35 + rainStrength * 0.9)
    #define LOOK_MIST_TINT     vec3(1.02, 0.96, 1.08)
    #define LOOK_CLOUD_MUL     ((MOUNTAIN_CLOUDS < 0.0) ? 0.60 : MOUNTAIN_CLOUDS)
    #define LOOK_CLOUD_Y_LOW   110.0
    #define LOOK_CLOUD_Y_HIGH  190.0
    #define LOOK_FOREST_FOG    (((FOREST_FOG < 0.0) ? 0.20 : FOREST_FOG) * 0.42)
#endif
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"

#ifdef VERTEX
out vec2 texcoord;
void main() {
    gl_Position = ftransform();
    texcoord = gl_MultiTexCoord0.xy;
}
#endif

#ifdef FRAGMENT

uniform sampler2D colortex0;
uniform vec4 rw_params0;      // Realistic Waves sea state (z: storm 0-1); 0 without the mod
uniform sampler2D colortex1;
uniform sampler2D colortex3;   // (0,0): Distant Horizons far land on, smoothed (composite1)
uniform sampler2D colortex2;   // r: whitecaps and surf, g: falls: strand field / surfaces: a fall lands here (gbuffers_water), b: heat of lava and fire,
                               // with its distance in g (gbuffers_terrain)
#ifdef HAS_HEAT
const bool colortex2MipmapEnabled = true;   // blurred heat, for the warm light, haze and embers around lava (lib/heat.glsl)
#endif
uniform sampler2D colortex5;   // light added in front of the scene: beams, lamps, eyes
uniform sampler2D depthtex0;
uniform sampler2D seaMap;        // 1 = open sea, 0 = river or lake (shaders.properties, openSea)
uniform sampler2D depthtex1;
uniform float hearthSettle;      // 1 just after a teleport, fading to 0 (shaders.properties)
#ifdef DISTANT_HORIZONS
uniform sampler2D dhDepthTex0;   // Distant Horizons depth, with water
uniform sampler2D dhDepthTex1;   // ... without water (the sea floor)
uniform mat4 dhProjectionInverse;
uniform int dhRenderDistance;     // Iris provides this as an int (blocks)
#endif

in vec2 texcoord;

#include "/lib/sky.glsl"
#include "/lib/shadows.glsl"
#include "/lib/lighting.glsl"
#include "/lib/water.glsl"
#include "/lib/winter.glsl"
#ifdef HAS_HEAT
#include "/lib/heat.glsl"
#endif

#ifdef HAS_FALL_MIST
/* RENDERTARGETS: 0,6 */
layout(location = 1) out vec4 outMist;   // the foot of a tall fall, for final's mist
#else
/* RENDERTARGETS: 0 */
#endif
layout(location = 0) out vec4 outColor;

// Screen-space reflection against the opaque depth buffer
bool traceReflection(vec3 start, vec3 dir, float dither, out vec2 hitUV) {
    float stepLen = 0.4 + length(start) * 0.02;
    vec3 pos = start + dir * stepLen * dither;
    vec3 prev = start;

    for (int i = 0; i < 8; i++) {
        if (pos.z > -near) return false;
        vec3 screen = viewToScreen(pos);
        if (screen.x < 0.0 || screen.x > 1.0 || screen.y < 0.0 || screen.y > 1.0 || screen.z > 1.0) return false;

        float sceneDepth = texture(depthtex1, screen.xy).r;
        float sceneZ = screenToView(screen.xy, sceneDepth).z;
        float diff = sceneZ - pos.z; // > 0 means the ray is behind the scene

        if (diff > 0.0 && sceneDepth < 1.0) {
            if (diff < stepLen * 2.5 + 0.5) {
                // refine the hit with a short binary search
                vec3 a = prev, b = pos;
                for (int j = 0; j < 2; j++) {
                    vec3 m = (a + b) * 0.5;
                    vec3 ms = viewToScreen(m);
                    float mz = screenToView(ms.xy, texture(depthtex1, ms.xy).r).z;
                    if (mz - m.z > 0.0) b = m; else a = m;
                }
                hitUV = viewToScreen(b).xy;
                return true;
            }
            return false;
        }
        prev = pos;
        stepLen *= 1.9;
        pos += dir * stepLen;
    }
    return false;
}

// Clouds seen in the water: one noise lookup instead of the sky's two plus self-shadowing.
// Rippled reflections hide the difference, and it runs on every water pixel, so it has to be cheap.
vec4 getReflectedClouds(vec3 viewDir) {
#if !defined NETHER && !defined END && CLOUD_STYLE != 0
    vec3 dir = mat3(gbufferModelViewInverse) * viewDir;
    if (dir.y < 0.015) return vec4(0.0, 0.0, 0.0, 1.0);
    float t = (260.0 - cameraPosition.y) / dir.y;
    if (t < 0.0) return vec4(0.0, 0.0, 0.0, 1.0);
    vec2 p = (cameraPosition.xz + dir.xz * t + vec2(frameTimeCounter * 1.5, frameTimeCounter * 0.5)) * 0.0021;
    float coverage = CLOUD_COVERAGE + rainStrength * 0.35;
    float density = smoothstep(1.0 - coverage, 1.0 - coverage + 0.22, cloudFbm(p));
    if (density <= 0.0) return vec4(0.0, 0.0, 0.0, 1.0);
    vec3 col = getAmbientColor() * 1.25 + getDirectLightColor() * 0.35;
    float a = density * exp(-t * 0.00030) * smoothstep(0.015, 0.09, dir.y);
    return vec4(col * a, 1.0 - a);
#else
    return vec4(0.0, 0.0, 0.0, 1.0);
#endif
}

// Water colour by style. Style 3 (Auto) picks by where the water is: the sea and low-lying water are the
// dark forest-lake look; lakes and tarns up in the mountains turn glacial turquoise (rock flour from the ice).
// surfaceY = world height of the water surface.
void waterLook(float surfaceY, out vec3 absorb, out vec3 tint, out float scatterK) {
    vec3 aLake = vec3(0.65, 0.30, 0.26), tLake = vec3(0.004, 0.018, 0.016); float kLake = 0.45;   // dark forest lake
    vec3 aGlac = vec3(0.55, 0.085, 0.065), tGlac = vec3(0.020, 0.200, 0.215); float kGlac = 0.55;  // glacial
    vec3 aClear = vec3(0.40, 0.10, 0.075), tClear = vec3(0.010, 0.050, 0.060); float kClear = 0.30; // clear
#if WATER_STYLE == 3
    float g = smoothstep(GLACIAL_START, GLACIAL_START + 25.0, surfaceY);
    absorb = mix(aLake, aGlac, g); tint = mix(tLake, tGlac, g); scatterK = mix(kLake, kGlac, g);
#elif WATER_STYLE == 2
    absorb = aLake; tint = tLake; scatterK = kLake;
#elif WATER_STYLE == 1
    absorb = aGlac; tint = tGlac; scatterK = kGlac;
#else
    absorb = aClear; tint = tClear; scatterK = kClear;
#endif
    // Frostlands storm ocean: in a thunderstorm the open sea goes blue-black and thick (spray and churned water), the
    // crest lips stay a touch green from the lake tint. Sea-level water only; rw_params0.z is the wave mod's own storm.
    float storm = clamp(rw_params0.z, 0.0, 1.0) * (1.0 - smoothstep(66.0, 76.0, surfaceY));
    tint = mix(tint, vec3(0.006, 0.014, 0.026), storm * 0.8);
    scatterK *= 1.0 + 0.6 * storm;
    absorb /= WATER_CLARITY;
    scatterK /= WATER_CLARITY;
}

// The sea hides its bed, near and far alike. Looking down, water mirrors only 2% of the sky: over a sunlit sandy bed that
// is nothing, so the shallows used to look like bare ground painted green, beside a dark and moving sea.
// deep: blocks of water straight down, path: along the view. Returns how much of the bed is hidden (0..1): a clear edge
// one block deep at the shore, half at two, shut from three. Mostly measured down, so the sea doesn't open into a window at
// your feet. Lakes and rivers above the sea keep their clear water.
float seaLevel(float surfaceY) {
    return smoothstep(60.0, 62.0, surfaceY) * (1.0 - smoothstep(64.0, 68.0, surfaceY));   // (nor pools in caves and cellars)
}
float seaMurk(float surfaceY, float deep, float path) {
    return smoothstep(0.6, 3.6, deep + 0.15 * max(path - deep, 0.0)) * seaLevel(surfaceY);
}

// Rivers and lakes at the height of the sea stay clear, so you see their bed. How much the water here is open sea (1) and not
// a river or a lake (0) comes from a map of the Frostlands (textures/sea_map.png, 12 blocks a pixel, x and z -7500 to
// 7500; sea beyond it), which changes over a hundred blocks and more through a river's mouth: the same answer near and far.
float openSea(vec2 worldXZ) {
#if defined NETHER || defined END
    return 1.0;
#else
    return RIVER_MURK > 0.999 ? 1.0 : mix(smoothstep(0.05, 0.95, texture(seaMap, worldXZ / 15000.0 + 0.5).r), 1.0, RIVER_MURK);
#endif
}

// Some rivers run into the sea one block above it: a real step in the water. Towards a river the depth is counted from the
// sea's own level, or that one block turned the step into a dark, square-cornered patch.
float seaDeep(float deep, float surfaceY, float open) {
    return deep - clamp(surfaceY - 62.889, 0.0, 1.0) * smoothstep(1.0, 0.9, open);
}

// The body of that sea: paler over the shallows (light comes back up off the sand) and slowly darker out to deep water,
// so there is no edge where the bed drops away; and each wave has a lit and a dark side, or it is flat paint from above.
// wn: the surface's normal in world space.
vec3 seaBody(vec3 tint, float deep, vec3 wn) {
    float storm = clamp(rw_params0.z, 0.0, 1.0);
    vec3 c = mix(vec3(0.016, 0.052, 0.050) * (1.0 - 0.6 * storm), tint, smoothstep(1.0, 9.0, deep));
    vec3 L = mat3(gbufferModelViewInverse) * shadowLightPosition;
    float side = dot(wn.xz, normalize(L.xz + vec2(1e-3)));
    return c * (1.0 + clamp(side * 4.0, -0.6, 0.9));
}
// a rough sea seen from above still shows some sky
const float SEA_SKY = 0.055;

// GGX highlight for the sun on the water
float sunGlint(vec3 n, vec3 V, vec3 L, float roughness, float maxGlint) {
    vec3 H = normalize(L - V);
    float NdotH = max(dot(n, H), 0.0);
    float NdotL = max(dot(n, L), 0.0);
    float a2 = roughness * roughness * roughness * roughness;
    float d = NdotH * NdotH * (a2 - 1.0) + 1.0;
    float D = a2 / (3.14159 * d * d);
    float F = 0.02 + 0.98 * pow(1.0 - max(dot(H, -V), 0.0), 5.0);
    return min(D * F * NdotL * 0.25, maxGlint);
}

// colortex1 b: block light, and on a falling sheet (data.a 0.1..0.5) also the height of the sheet's top edge in its
// block, packed below it by gbuffers_water (r2). x: block light 0..1, y: top edge height (1 on surfaces).
vec2 waterB(vec4 data) {
    if (data.a > 0.5) return vec2(data.b, 1.0);
    float x = data.b * 256.0;
    return vec2(floor(x) / 255.0, clamp((fract(x) - 0.02) / 0.94, 0.0, 1.0));
}

// The least light white water and streams get: the same floor terrain gets (lib/lighting.glsl), Indoor Ambient included.
// v1.8.5: it was a flat +0.01, twice terrain's floor outdoors and 6x the light on cave walls, so foam and cave streams
// glowed in the dark.
vec3 waterMinLight(float skyLight) {
    // (only the floor of Indoor Ambient: white water's own block light is added separately)
    return vec3(0.005, 0.006, 0.008) + nightVision * vec3(0.25) + indoorLight(skyLight, 0.0);
}

// stream: 0..1, how much this pixel is a running stream (Flowing Streams; 0 on still water and on falling sheets)
// fall: on a falling sheet (from fallShape): x how far below the top of the fall (blocks), y how thin (its outer edges),
// z the glow of white water and spray at its foot, w the strand field; on a surface: x how close a fall lands (mist)
// bedDepth: how deep the sea is here down to its bed, whatever stands in it; 0 = not known
vec3 renderWater(vec3 color, vec4 data, float depth0, vec3 viewPos, vec3 viewDir, float dist, float foam, float stream, vec4 fall, float bedDepth) {
    bool top = data.a > 0.5;
    float skyLight = top ? (data.a - 0.6) / 0.4 : (data.a - 0.15) / 0.3;
    skyLight = clamp(skyLight, 0.0, 1.0);
    float blockLight = waterB(data).x;
    vec3 n = decodeNormal(data.rg);
    vec3 wn = mat3(gbufferModelViewInverse) * n;
    vec3 playerPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
    float noise = ign(gl_FragCoord.xy);

    vec3 sunCol = getDirectLightColor();
    float surfShadow = 0.0;
#if !defined NETHER && !defined END
    surfShadow = getShadow(playerPos, vec3(0.0, 1.0, 0.0), noise) * smoothstep(0.02, 0.25, skyLight);
#endif

    // --- refraction: look at the bottom through the bent surface
#if OLD_HALLS > 0 && !defined NETHER && !defined END
    float hall = hallAmount();
#endif
    float depth1 = texture(depthtex1, texcoord).r;
    float rawDepth = depth1 >= 1.0 ? 64.0 : distance(screenToView(texcoord, depth1), viewPos);
    vec2 refrUV = texcoord;
    if (top) {
        // bend the view by the surface normal in screen space, gently (it used to shift up to 6% of the screen)
        // (a running stream bends the bed more, so the blocks under it waver instead of showing as crisp boxes)
        float refrCalm = 1.0;
    #if OLD_HALLS > 0 && !defined NETHER && !defined END
        if (hall > 0.0) refrCalm = mix(1.0, 0.48, hall * (1.0 - stream));
    #endif
        vec2 offset = n.xy * vec2(1.0, viewWidth / viewHeight) * 0.025 * refrCalm * (1.0 + 1.5 * stream) * clamp(rawDepth * 0.35, 0.0, 1.0) / (1.0 + dist * 0.05);
        vec2 bent = clamp(texcoord + offset, 0.001, 0.999);
        // fade the bend out smoothly where the bent sample isn't underwater (shore, fish, plants, the hand):
        // the old hard on/off switch made things under the water jump back and forth as ripples moved
        float okDepth = smoothstep(0.0, 0.0006, texture(depthtex1, bent).r - depth0);
        float okWater = smoothstep(0.1, 0.3, texture(colortex1, bent).a);
        refrUV = mix(texcoord, bent, okDepth * okWater);
    }
    vec4 behindTexel = texture(colortex0, refrUV);
    vec3 refracted = behindTexel.rgb;
    float floorDepth = texture(depthtex1, refrUV).r;
    vec3 floorView = screenToView(refrUV, floorDepth);
    float waterDepth = floorDepth >= 1.0 ? 64.0 : distance(floorView, viewPos);
    if (!top) waterDepth = min(waterDepth, 1.5);

    // --- caustics: rippling sunlight on the bottom
#ifdef CAUSTICS
    if (top && floorDepth < 1.0 && dist < 40.0) {
        vec3 floorWorld = (gbufferModelViewInverse * vec4(floorView, 1.0)).xyz + cameraPosition;
        float c = getCaustics(floorWorld.xz);
        float strength = surfShadow * exp(-waterDepth * 0.22) * clamp(waterDepth * 1.5, 0.0, 1.0);
        refracted *= 1.0 + c * 3.0 * strength * clamp(luminance(sunCol) / 2.5, 0.0, 1.0);
    }
#endif

    // --- absorption: red fades first, so deep water turns teal then blue
    vec3 absorb, waterTint; float scatterK;
    waterLook(playerPos.y + cameraPosition.y, absorb, waterTint, scatterK);
#if OLD_HALLS > 0 && !defined NETHER && !defined END
    if (hall > 0.0) {
        absorb = mix(absorb, vec3(0.95, 0.42, 0.36) / WATER_CLARITY, hall);
        waterTint = mix(waterTint, vec3(0.002, 0.011, 0.011), hall);
    }
#endif
    float scatterAmount = 1.0 - exp(-waterDepth * scatterK);
    vec3 transmit = exp(-absorb * waterDepth);
#if OLD_HALLS > 0 && !defined NETHER && !defined END
    if (hall > 0.0) transmit *= mix(vec3(1.0), vec3(0.68, 0.82, 0.80), hall * clamp(waterDepth * 0.45, 0.0, 1.0));
#endif
    float murk = 0.0;
    if (top && wn.y > 0.0) {   // (seen from above only: from below you look out through it)
        float deep = floorDepth >= 1.0 ? 64.0 : max(playerPos.y - (gbufferModelViewInverse * vec4(floorView, 1.0)).y, 0.0);
        // The bed takes the sea's smooth depth, so its steps don't cut the water into light and dark patches. That is known only
        // where the waves are drawn: handed over to the measured depth before they end. Whatever stands clear of the bed (a
        // shark, a swimmer, a hull) takes its own depth and stays readable near the surface. Seagrass and kelp (marked by
        // gbuffers_lit) reach up out of a hidden bed, so they are hidden as deep as the bed is.
        float known = bedDepth > 0.0 ? 1.0 - smoothstep(WAVE_RANGE * 0.6, WAVE_RANGE * 0.92, dist) : 0.0;
        float weed = floorDepth < 1.0 ? clamp((1.0 - behindTexel.a) / 0.27, 0.0, 1.0) : 0.0;
        float own = mix(bedDepth, deep, smoothstep(1.5, 3.0, abs(bedDepth - deep)));
        deep = mix(deep + 2.0 * weed, mix(own, max(bedDepth, deep), weed), known);
        float surfaceY = playerPos.y + cameraPosition.y, open = openSea(playerPos.xz + cameraPosition.xz);
        float extra = max(waterDepth - deep, 0.0);
        deep = seaDeep(deep, surfaceY, open);
        murk = seaMurk(surfaceY, deep, deep + extra);
        // not in running streams, not under a roof, and not in rivers and lakes
        murk *= (1.0 - stream) * smoothstep(0.1, 0.5, skyLight) * open;
    #if OLD_HALLS > 0 && !defined NETHER && !defined END
        if (hall > 0.0) murk *= 1.0 - hall * 0.85;
    #endif
        transmit *= 1.0 - murk;
        scatterAmount = mix(scatterAmount, 1.0, murk);
        waterTint = mix(waterTint, seaBody(waterTint, deep, wn), murk);
    }
    vec3 wTorch = getTorchLight(blockLight) * 0.3;
    vec3 wMin = waterMinLight(skyLight);
#if OLD_HALLS > 0 && !defined NETHER && !defined END
    if (hall > 0.0) {
        vec3 hwTorch = HALL_FIRE * (luminance(wTorch) * hallReach(blockLight));
        vec3 hwMin = vec3(0.006, 0.010, 0.018) + nightVision * vec3(0.25);
        wTorch = mix(wTorch, hwTorch, hall);
        wMin = mix(wMin, hwMin, hall);
    }
#endif
    vec3 scatterCol = waterTint *
        (getAmbientColor() * skyLight * skyLight * 2.4 + sunCol * surfShadow * 0.35 + wTorch + 0.01);
    vec3 body = refracted * transmit + scatterCol * scatterAmount;
#if OLD_HALLS > 0 && !defined NETHER && !defined END
    if (hall > 0.0 && top) {
        // Faint green-teal glow rising from deeper water below
        float deepGlow = smoothstep(0.35, 3.2, waterDepth) * (0.55 + 0.45 * smoothstep(2.5, 9.0, waterDepth));
        float viewDown = clamp(dot(-viewDir, n), 0.0, 1.0);
        vec3 wpW = playerPos + cameraPosition;
        float tmW = mod(frameTimeCounter, 3600.0);
        float swirl = 0.72 + 0.28 * valueNoise(wpW.xz * 0.22 + vec2(tmW * 0.05, -tmW * 0.035));
        body += vec3(0.0018, 0.011, 0.012) * deepGlow * (0.35 + 0.65 * viewDown) * swirl * (1.0 - 0.5 * foam) * hall;
    }
#endif
#ifdef WATER_STREAMS
    if (stream > 0.0) {
        // a running stream is stirred up and full of bubbles: it scatters light, so the bed shows through softly, and it
        // turns a clearer green where it runs gently (white water, from gbuffers_water, takes over where it's rough)
        vec3 streamCol = vec3(0.075, 0.19, 0.16) *
            (getAmbientColor() * skyLight * skyLight * 1.7 + sunCol * surfShadow * 0.30 + wTorch + wMin);
        float murk = stream * (0.55 + 0.25 * foam) * clamp(waterDepth * 2.0, 0.0, 1.0);
        body = mix(body, streamCol, murk);
    }
#endif

    // --- reflection
    float cosTheta = clamp(dot(-viewDir, n), 0.0, 1.0);
    float fresnel = 0.02 + 0.98 * pow(1.0 - cosTheta, 5.0);
#if OLD_HALLS > 0 && !defined NETHER && !defined END
    if (hall > 0.0 && top) {
        float calmF = clamp(0.08 + 0.88 * pow(1.0 - cosTheta, 4.0), 0.0, 0.92);
        fresnel = mix(fresnel, calmF, hall * (1.0 - stream));
    }
#endif
    float mirror = fresnel;   // (clouds and the reflection trace only where it really mirrors: SEA_SKY alone doesn't pay for them)
    fresnel = max(fresnel, SEA_SKY * murk);
    vec3 R = reflect(viewDir, n);
    // clouds in the reflection only where the reflection actually shows (glancing angles), drawn the cheap way
    // (they fade in: switched on at one angle they drew a hard ring on the sea around you)
    float mirrorIn = mix(1.0, smoothstep(0.05, 0.16, mirror), seaLevel(playerPos.y + cameraPosition.y));
#if OLD_HALLS > 0 && !defined NETHER && !defined END
    if (hall > 0.0 && top) mirrorIn = mix(mirrorIn, 1.0, hall * (1.0 - stream));
#endif
    float cloudMin = 0.05;
#if OLD_HALLS > 0 && !defined NETHER && !defined END
    if (hall > 0.0 && hall * (1.0 - smoothstep(0.15, 0.85, eyeBrightnessSmooth.y / 240.0)) > 0.995) cloudMin = 2.0;
#endif
    vec4 reflClouds = mirror > cloudMin ? mix(vec4(0.0, 0.0, 0.0, 1.0), getReflectedClouds(R), mirrorIn) : vec4(0.0, 0.0, 0.0, 1.0);
    vec3 reflection = (getSkyColor(R) * reflClouds.a + reflClouds.rgb) * (skyLight * skyLight * 0.95 + 0.05);
#if OLD_HALLS > 0 && !defined NETHER && !defined END
    if (hall > 0.0) reflection *= mix(1.0, 0.92, hall * (1.0 - skyLight * 0.6));
#endif
#if GOLDEN_GROVE > 0 && !defined NETHER && !defined END
    reflection *= mix(vec3(1.0), vec3(1.10, 1.25, 1.10), groveK());   // Golden Grove: dark teal water, not a pale mirror
#endif
#ifdef WATER_REFLECTIONS
    vec2 hitUV;
    // far water and rays pointing up into the sky just reflect the sky (most of the open ocean): skip the trace
    float rUp = (mat3(gbufferModelViewInverse) * R).y;
    // (v1.8.5: not on falling sheets or thick white water, which scatter instead of mirroring: the crisp reflected
    //  trees on frothy water looked fake, and those pixels skip the ray march)
    if (top && foam < 0.75 && dist < 48.0 && mirror > 0.05 && rUp > 0.02 && traceReflection(viewPos, R, noise, hitUV)) {
        // a hit on something under the water surface isn't a reflection: ignore it (those flashed in and out)
        bool underwater = texture(depthtex0, hitUV).r < texture(depthtex1, hitUV).r - 1e-5;
        vec2 edge = smoothstep(0.0, 0.08, hitUV) * smoothstep(1.0, 0.92, hitUV);
        if (!underwater) reflection = mix(reflection, texture(colortex0, hitUV).rgb, edge.x * edge.y * smoothstep(0.02, 0.10, rUp) * mirrorIn * (1.0 - 0.6 * stream));
    }
#endif

#ifdef WATERFALL_SHEET
    // falling water is broken up and frothy: it doesn't mirror the sky like a glassy panel, except the smooth glassy
    // tongue where it first pours over the lip (r2), which shows the sky in long streaks
    float fAer = smoothstep(0.1, 2.4, fall.x);                       // how far it has fallen: 0 at the lip, 1 a couple of blocks down
    // (capped: at a glancing angle the side of a step read as a pale glass pane)
    if (!top) fresnel = min(fresnel * mix(0.65, 0.30, fAer) * (0.5 + 0.8 * fall.w) * (1.0 - 0.6 * fall.y), 0.10);
#endif
#ifdef WATER_STREAMS
    // nor does a running stream mirror the sky like a pond (r2: 0.55 -> 0.75; at a glancing angle the thin flowing films
    // spreading off a step still read as pale glass)
    fresnel *= 1.0 - 0.75 * stream;
#endif
    // moving water (streams, falls, the white water on them) is rough: broad, broken highlights instead of a flat mirror
    // sparkle (v1.8.5, Sid: "glossiness that's sparking out in a flat form"). Still lakes and the sea keep their look.
    float moving = top ? stream : 1.0;
    float rough = top ? mix(0.16, 0.44, stream) : 0.65;
    rough = mix(rough, 0.88, clamp(foam, 0.0, 1.0) * moving);
    rough = max(rough, moving * clamp(dist * 0.006, 0.0, 0.3));       // further off, each pixel covers more ripples
    fresnel *= 1.0 - 0.8 * clamp(foam, 0.0, 1.0) * moving;             // froth scatters instead of mirroring the sky
    vec3 result = mix(body, reflection, fresnel);
    // Golden Grove falls: soft and see-through, white only at the lip, at broken edges and where they boil at the foot
    float fallG = 0.0, fallWhite = 1.0, streak = 1.0;
#if GOLDEN_GROVE > 0 && !defined NETHER && !defined END && defined WATERFALL_SHEET
    if (!top) {
        fallG = smoothstep(0.10, 0.45, groveK());
        fallWhite = max(1.0 - smoothstep(0.12, 0.60, fall.x), max(fall.z, 0.7 * smoothstep(0.45, 0.90, fall.y)));
        streak = smoothstep(0.34, 0.72, fall.w);
    }
#endif
#ifdef WATERFALL_SHEET
    vec3 behind = refracted;   // the scene behind a falling sheet (for its soft edges, below)
    vec3 through = vec3(0.0);  // light shining through a falling sheet
    if (!top) {
        // r2: the glassy part of a fall is a tongue of green water: the wall behind shows through dimmed and tinted,
        // darker where it's thick (the middle) and clearer at the thin outer edges; the old body was a pale wash of the
        // wall, which with the milky white on top read as one flat blue strip
        // thicker where more water lies behind the face (the lip of a deep pool: its sandy bed used to shine through
        // pale), thinner over the air gap in front of a wall; and much thinner at the edges
        float thick = (1.0 - 0.7 * fall.y) * clamp(0.45 + 0.25 * distance(floorView, viewPos), 0.45, 1.0);
        vec3 sheetLight = getAmbientColor() * skyLight * skyLight + sunCol * surfShadow * 0.22 + wTorch + wMin;
    #if OLD_HALLS > 0 && !defined NETHER && !defined END
        if (hall > 0.0) sheetLight *= mix(1.0, 0.70, hall);
    #endif
        vec3 glass = refracted * mix(vec3(1.0), mix(vec3(0.20, 0.40, 0.38), vec3(0.49, 0.65, 0.74), fallG), thick)
                   + vec3(0.035, 0.10, 0.10) * sheetLight * thick;
        result = mix(glass, reflection, fresnel);
        // the lip: the water curving over the edge catches the sky in a bright band
        float rim = (1.0 - smoothstep(0.0, 0.35, fall.x)) * (1.0 - 0.6 * fall.y) * (0.35 + 0.9 * fall.w);
        result += reflection * rim * 0.10 + sheetLight * rim * 0.08;
    #ifdef HAS_FALL_DETAIL
        // falling water is full of air, not clear glass: a pale blue body that builds as it drops, so the gaps between
        // the streaks read as water and not as the wall behind
        float aired = mix(0.30, 1.0, fAer) * (1.0 - 0.75 * fall.y);
        result = mix(result, mix(vec3(0.16, 0.34, 0.52), vec3(0.21, 0.37, 0.47), fallG) * sheetLight * (0.30 + 1.40 * fall.w), aired * mix(0.62, 0.46, fallG));
        result *= mix(1.0, mix(0.58, 0.90, streak), fallG);   // darker streaks between the ropes
        // and it lets light through: looking toward the sun or moon through a fall, it glows
        float mu = max(dot(viewDir, normalize(shadowLightPosition)), 0.0);
        float open = smoothstep(0.1, 0.6, skyLight);
        through = sunCol * vec3(0.60, 0.85, 1.0) * (0.05 * mu * mu + 0.22 * pow(mu, 8.0)) * (0.3 + fall.w) * (1.0 - 0.5 * fall.y) * open
                + getAmbientColor() * vec3(0.035, 0.060, 0.085) * skyLight * fall.w;
    #endif
    }
#endif
    result += vec3(0.040, 0.072, 0.054) * groveK() * skyLight * (1.0 - stream);   // Golden Grove: a dark teal body to the water
#if GOLDEN_GROVE > 0 && !defined NETHER && !defined END
    if (top && groveK() > 0.0 && dist < 90.0) {
        // little gold sparkles on the ripples toward the sun
        vec2 wq = playerPos.xz + cameraPosition.xz;
        float tw = valueNoise(wq * vec2(4.0, 7.0) + vec2(frameTimeCounter * 0.9, -frameTimeCounter * 1.3));
        float toward = pow(max(dot(R, normalize(sunPosition)), 0.0), 5.0);
        result += sunCol * smoothstep(0.80, 0.95, tw) * toward * (0.12 + 0.30 * surfShadow) * (1.0 - smoothstep(50.0, 90.0, dist)) * groveK();
    }
#endif
    float gold = 1.0 + 3.5 * groveK();   // Golden Grove: gold glints on the water
    result += sunCol * surfShadow * sunGlint(n, viewDir, normalize(shadowLightPosition), rough * gold, mix(6.0, 2.0, moving) * gold) * gold * (1.0 - foam);
    // whitecaps, breaking surf and waterfalls: white water, lit like snow
    if (foam > 0.0) {
        // lit a little below snow, and never fully opaque, so it reads as wet foam rather than painted white
        float foamSun = 0.32;
    #ifdef WATERFALL_SHEET
        // white water on a falling sheet is a little brighter where it turns toward the sun, so the curve over a lip and
        // the ropes of water show in it (surfaces keep the flat v1.8.3 lighting)
        if (!top) foamSun *= 0.8 + 0.6 * max(dot(wn, normalize(mat3(gbufferModelViewInverse) * shadowLightPosition)), 0.0);
    #endif
        vec3 foamCol = vec3(0.84, 0.89, 0.92) * (getAmbientColor() * skyLight * 1.05 + sunCol * surfShadow * foamSun + wTorch + wMin);
        float foamCover = 0.85;
    #ifdef WATERFALL_SHEET
        if (!top) {
            // r2: churned white water on a fall is brighter and more solid than surf (it's all bubbles, and lit from
            // every side), and glows where it boils up at the foot
            // its strands aren't all equally lit: brighter along the thick ropes, greyer between (the strand field)
            foamCol *= mix(0.74 + 0.50 * fall.w, 1.0, fall.z) * (1.10 + 0.45 * fall.z);
            foamCover = 0.95;
        #ifdef HAS_FALL_DETAIL
            // blue in the thinner white, bright in the heart of each streak (the foot stays white)
            foamCol *= mix(mix(vec3(0.66, 0.82, 1.04), vec3(1.08), smoothstep(0.44, 0.80, fall.w)), vec3(1.0), fall.z);
        #endif
        }
    #endif
    #if OLD_HALLS > 0 && !defined NETHER && !defined END
        if (hall > 0.0) {
            if (!top) {
                foamCol *= mix(vec3(1.0), vec3(0.50, 0.62, 0.58), hall);
                foamCover = mix(foamCover, 0.80, hall);
            } else {
                foamCol *= mix(vec3(1.0), vec3(0.68, 0.78, 0.75), hall);
            }
        }
    #endif
        if (fallG > 0.0) {
            // grey-blue in the sheet, a little warm on the side toward the sun; the light follows the shade it stands in
            foamCol *= mix(vec3(1.0), mix(vec3(0.43, 0.56, 0.73), vec3(0.92), fallWhite), fallG);
            foamCol *= mix(vec3(1.0), vec3(1.14, 1.00, 0.82), fallG * surfShadow * max(dot(wn, normalize(mat3(gbufferModelViewInverse) * shadowLightPosition)), 0.0));
            foamCover *= mix(1.0, mix(mix(0.22, 0.62, streak), 1.0, fallWhite), fallG);
        }
        result = mix(result, foamCol, foam * foamCover);
    }
#ifdef WATERFALL_SHEET
    if (!top) {
        // a falling sheet seen edge-on thins out into what's behind it (v1.8.5: its sides were razor-straight voxel
        // edges); white water stays more solid
        // (r2: wider, and white water fades too: the side of a stream seen edge-on was a pale glass panel)
        float edgeSoft = smoothstep(0.0, 0.45, cosTheta);
        result = mix(behind, result, mix(edgeSoft, 1.0, clamp(foam, 0.0, 1.0) * 0.35));
        result += through * edgeSoft;
    } else if (fall.x > 0.0) {
        // mist over the water where a fall lands: a soft bright haze, not patchy like the foam
        vec3 mistCol = vec3(0.80, 0.86, 0.90) * (getAmbientColor() * skyLight * 1.05 + sunCol * surfShadow * 0.25 + wTorch + wMin);
    #if OLD_HALLS > 0 && !defined NETHER && !defined END
        if (hall > 0.0) mistCol *= mix(vec3(1.0), vec3(0.60, 0.72, 0.68), hall);
        mistCol *= mix(vec3(1.0), vec3(1.14, 1.00, 0.80), groveK());   // warm spray
    #endif
        vec3 wpM = playerPos + cameraPosition;
        float tmM = mod(frameTimeCounter, 3600.0);
        float puff = valueNoise(wpM.xz * 1.3 + vec2(tmM * 0.25, -tmM * 0.18));   // drifting, so it isn't block-shaped
        result = mix(result, mistCol, fall.x * fall.x * (0.08 + 0.30 * puff));
    }
#endif
    return result;
}

// Where falls meet pools and lips (Water Joins and Waterfall Splash). Only on moving water (gbuffers_water marks it in
// colortex2.a), so still lakes and the open sea cost nothing extra.
// - The foot of a fall: a falling sheet just above the water it lands in turns to white water, so the sheet runs into
//   the splash on the surface (gbuffers_water) with no cut line. Two taps a little below this point.
// - Water Joins: the normal (and the white water) is blended with the water just across an edge: a lip, the foot of a
//   fall, the corner of a falling column. The flat faces of the blocks then shade like water curving round, not like a
//   box. 4 or 8 taps around the pixel, about a third of a block out, skipped where the taps land on another surface.
// - Flowing Streams: a little white water along the banks of a running stream (taps that land on the ground or a wall
//   right beside the water). Uses the same taps, so only with Water Joins on.
// Cost (v1.8.5): only moving-water pixels (colortex2.a) call this. Each Water Joins tap fetches colortex1 first and
// stops there when the tap can't matter (off the water, with no stream bank to look for); surface-beside-surface taps
// (most of a stream) take colortex2 only, with no depth; only taps across an edge or onto the bank read depth. Taps
// only within JOIN_RANGE (Fast 48 blocks, Smooth 64, eased out over the last fifth).
// screenToView for a plain perspective projection, in a handful of ops instead of a mat4 multiply and divide. Exact
// without off-centre terms; if the projection carries view bobbing it is slightly off, so the Water Joins loop works
// out the centre pixel with it too, and only distances between nearby points are compared (the errors cancel).
vec3 tapView(vec2 uv, float depth) {
    float z = -gbufferProjection[3][2] / (depth * 2.0 - 1.0 + gbufferProjection[2][2]);
    return vec3((uv * 2.0 - 1.0) * (-z) / vec2(gbufferProjection[0][0], gbufferProjection[1][1]), z);
}
// Falling sheets (r2): what a fall looks like depends on where on the fall you are, which gbuffers_water can't see (each
// block of a fall is drawn on its own). Real falls pour over the lip as a smooth glassy tongue, break up into white strands
// as they drop, thin out and turn clear at their edges, and boil up white at the foot with spray above it. A few taps on
// the sheet itself find out:
// - how far below the top of the fall this point is: 3 taps at the middle of the 1, 2 and 3 blocks above (a tap that is
//   off screen or hidden behind something counts as more fall), plus where in its own block this point sits, so it runs
//   on smoothly from block to block (the top of a fall is taken to be ~0.85 up its top block, where a lip pours over);
// - its outer edges: 2 taps at the middle of the blocks to either side, across the sheet;
// - its foot: 3 taps 0.3, 0.75 and 1.45 blocks below, for the water or ground it lands on (v1.8.5).
// 8 colortex1 and depth fetches on falling-sheet pixels only; nothing anywhere else.
// Is there falling sheet at q (player space), at about that depth? 1 yes, 0 no, -1 can't tell (off screen, or hidden
// behind something nearer).
float sheetTap(vec3 q) {
    vec3 sq = viewToScreen((gbufferModelView * vec4(q, 1.0)).xyz);
    if (sq.x < 0.0 || sq.x > 1.0 || sq.y < 0.0 || sq.y > 1.0) return -1.0;
    float d = textureLod(depthtex0, sq.xy, 0.0).r;
    float zq = gbufferProjection[3][2] / (sq.z * 2.0 - 1.0 + gbufferProjection[2][2]);   // -view z of q, and of what's there
    float zt = gbufferProjection[3][2] / (d * 2.0 - 1.0 + gbufferProjection[2][2]);
    if (zt < zq - 0.45) return -1.0;
    float da = textureLod(colortex1, sq.xy, 0.0).a;
    return (da > 0.1 && da <= 0.5 && abs(zt - zq) < 0.6) ? 1.0 : 0.0;
}

// foam: in, gbuffers_water's white water (fallback); out, the white water for this point of the fall.
// field: the strand field (colortex2 g). Returns renderWater's fall vector.
// mist: out, for a tall fall's foot: x how much mist starts here, y the height it lands at (from the eye)
vec4 fallShape(vec4 data, vec3 viewPos, float dist, float field, inout float foam, inout vec2 mist) {
    vec3 pW = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
    vec3 wp = pW + cameraPosition;
    float tm = mod(frameTimeCounter, 3600.0);
    float noise = ign(gl_FragCoord.xy);
    vec3 sN = mat3(gbufferModelViewInverse) * decodeNormal(data.rg);
    sN = normalize(vec3(sN.x, 0.0, sN.z) + vec3(1e-4, 0.0, 0.0));   // out of the sheet, level

    vec3 A = abs(sN.x) > abs(sN.z) ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0);
    float fy = fract(wp.y);
    float hTop = waterB(data).y;                                    // this face's top edge, up its block (gbuffers_water)
    float topDist = hTop < 0.95 ? max(hTop - fy, 0.0) : 1.5, thin = 0.0;
#ifdef WATERFALL_SHEET
    // how far below the top of the fall
    vec3 mid = vec3(pW.x, pW.y - fy + 0.5, pW.z);                   // the middle of this block, on the sheet
    float above = 0.0;
    for (int k = 1; k <= 3; k++) {
        if (sheetTap(mid + vec3(0.0, float(k), 0.0)) == 0.0) break;
        above += 1.0;
    }
    // (a face that tops out inside its block is the top of the fall: its own top edge is exact; above that, the top block
    //  of a fall is taken to pour over ~0.85 up)
    topDist = hTop < 0.95 ? max(hTop - fy, 0.0) : max(above + 0.85 - fy, 0.0);

    // the outer edges: the blocks to either side across the sheet (a block grid axis: falls are made of blocks)
    float fa = fract(dot(wp, A));
    float edgeD = 9.0;
    if (sheetTap(pW + A * (1.5 - fa)) == 0.0) edgeD = 1.0 - fa;
    if (sheetTap(pW - A * (0.5 + fa)) == 0.0) edgeD = min(edgeD, fa);
    // frayed: the edge wanders in and out along the fall, and moves with it
    float fray = valueNoise(vec2(dot(wp, A) * 3.0, wp.y * 0.8 + tm * WATERFALL_SPEED * 0.8));
#ifdef HAS_FALL_DETAIL
    thin = 1.0 - smoothstep(0.0, 0.12 + 0.62 * fray, edgeD);       // ragged sides
#else
    thin = 1.0 - smoothstep(0.0, 0.22 + 0.36 * fray, edgeD);
#endif

    // white water: sparse thin strands where it pours over the lip, thickening as it falls until it's mostly white with
    // darker gaps; less of it, and fainter, toward the thin edges
    float aer = smoothstep(0.1, 2.4, topDist);
    // (crisp strands, not a soft partial white: a thin milky veil over the whole face read as frosted glass)
#ifdef HAS_FALL_DETAIL
    float thr = mix(0.73, 0.41, aer);
#else
    float thr = mix(0.74, 0.44, aer);
#endif
    float white = smoothstep(thr - 0.07, thr + 0.07, field) * mix(0.80, 0.95, aer) * WATERFALL_FOAM;
    white *= 1.0 - 0.85 * thin;
  #ifdef HAS_FALL_DETAIL
    // the lip: the water bends over smooth and clear, then breaks into a soft ragged roll of foam just below; only where
    // it really goes on down (not on a stream's steps)
    if (topDist < 0.85 && sheetTap(pW - vec3(0.0, 1.25, 0.0)) == 1.0) {
        float roll = valueNoise(vec2(dot(wp, A) * 3.2, (wp.y + tm * WATERFALL_SPEED * 0.45) * 2.2));
        float band = smoothstep(0.04, 0.26, topDist + (roll - 0.5) * 0.16) * (1.0 - smoothstep(0.26, 0.45 + 0.40 * roll, topDist));
        white = max(white, band * (0.30 + 0.60 * roll) * (1.0 - 0.6 * thin) * WATERFALL_FOAM);
    }
  #endif
#else
    float white = foam;   // (Minecraft's own texture: gbuffers_water's white water as it was)
#endif

    // the foot: where it lands on water or ground, found with three taps below (v1.8.5)
    float glow = 0.0;
    if (WATERFALL_SPLASH > 0.0) {
        float land = 9.0;   // how high this point of the falling sheet is above what it lands on
        for (int i = 0; i < 3; i++) {
            vec3 q = pW - vec3(0.0, i == 0 ? 0.3 : (i == 1 ? 0.75 : 1.45), 0.0);
            vec3 sq = viewToScreen((gbufferModelView * vec4(q, 1.0)).xyz);
            if (sq.x < 0.0 || sq.x > 1.0 || sq.y < 0.0 || sq.y > 1.0) continue;
            float da = textureLod(colortex1, sq.xy, 0.0).a;
            if (da > 0.1 && da <= 0.5) continue;                 // still the falling sheet
            float sd = textureLod(depthtex0, sq.xy, 0.0).r;
            if (sd >= 1.0) continue;
            vec3 h = (gbufferModelViewInverse * vec4(screenToView(sq.xy, sd), 1.0)).xyz;
            // solid ground counts only in front of the sheet or under it, not the cliff behind the fall
            if (da <= 0.1 && dot(h - pW, sN) < -0.3) continue;
            float dy = pW.y - h.y;
            if (dy > -0.15 && dy < 2.0 && length(h.xz - pW.xz) < 2.5) land = min(land, max(dy, 0.0));
        }
        // a band of solid boiling white just above the landing, rising in uneven tongues (plume) and higher up the ropes
        // already streaming down; then a veil of spray up to ~2 blocks: the fall dissolves into its splash
        float plume = valueNoise(vec2(dot(wp, A) * 2.2, wp.y * 1.4 - tm * 2.5));
        // (r2: only where the water has really dropped: the low side of a thin film of water over the ground, or the
        //  edge of a stream, isn't a fall, and its foot used to draw a hard white outline round every such edge)
        float drop = smoothstep(0.15, 0.6, topDist + min(land, 3.0));
        float foot = (1.0 - smoothstep(0.15, 0.95 + 0.5 * white + 0.6 * plume, land)) * drop;
        float spray = (1.0 - smoothstep(0.3, 2.6, land)) * (0.35 + 0.40 * plume) * drop;
        white = max(white, max(foot * (1.0 + 0.3 * noise), spray) * WATERFALL_SPLASH);
        glow = max(foot, spray * 0.6) * WATERFALL_SPLASH;
    #ifdef HAS_FALL_MIST
        // mist only from a drop of two blocks or more: stream steps and spills stay calm
        mist = vec2(glow * smoothstep(1.3, 2.5, topDist + min(land, 2.0)), pW.y - min(land, 2.0));
    #endif
    }
    foam = clamp(white, 0.0, 1.0);
    return vec4(topDist, thin, glow, field);
}

#if WATER_JOINS == 1
    #define JOIN_RANGE 48.0
#else
    #define JOIN_RANGE 64.0
#endif
void waterJoins(inout vec4 data, inout float foam, vec3 viewPos, float depth0, float dist, inout float stream) {
    bool top = data.a > 0.5;
    vec3 pW = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
    float noise = ign(gl_FragCoord.xy);

#if WATER_JOINS > 0
    if (dist >= JOIN_RANGE) return;
    #if WATER_JOINS == 1
    const int TAPS = 4;
    #else
    const int TAPS = 8;
    #endif
    vec3 n = decodeNormal(data.rg);
    vec2 px = 1.0 / vec2(viewWidth, viewHeight);
    vec3 vC = tapView(texcoord, depth0);   // this pixel, unprojected the same way as the taps
    float ppb = gbufferProjection[1][1] * 0.5 * viewHeight / max(-viewPos.z, 0.05);   // pixels per block here
    float r = clamp(0.32 * ppb, 1.5, 28.0);
    #ifdef WATER_STREAMS
    bool wantBank = stream > 0.0;     // taps off the water only matter beside a running stream (the bank)
    #else
    bool wantBank = false;
    #endif
    vec3 nSum = vec3(0.0);
    float wSum = 0.0, fMax = 0.0, bank = 0.0;
    // turned a little from pixel to pixel (a full turn of noise left a screen-door stipple along the edges); one sin/cos
    // for the first tap, then each next tap is the last one turned by a fixed step
    float a0 = (0.5 + (noise - 0.5) * 0.35) * (6.2831853 / float(TAPS));
    vec2 dir = vec2(cos(a0), sin(a0));
    const float STEP_A = 6.2831853 / float(TAPS);
    const mat2 TURN = mat2(cos(STEP_A), sin(STEP_A), -sin(STEP_A), cos(STEP_A));
    for (int i = 0; i < TAPS; i++) {
        if (i > 0) dir = TURN * dir;
        float ri = (TAPS == 8 && (i & 1) == 1) ? r * 0.55 : r;
        vec2 uv = texcoord + dir * ri * px;
        if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) continue;
        vec4 d = textureLod(colortex1, uv, 0.0);
        bool isW = d.a > 0.1;
        if (!isW && !wantBank) continue;                                               // not water, no bank to find
        // surface beside surface: never blended, so the ripples and waves on rivers stay sharp. (v1.8.5: the stream blend
        // used to be averaged over these taps too; gbuffers_water now makes it smooth from the block corners, so a tap
        // here costs one fetch, and the middle of a stream 4 fetches in all, was 12)
        if (top && d.a > 0.5) continue;
        vec3 vT = tapView(uv, textureLod(depthtex0, uv, 0.0).r);
        float td = distance(vT, vC);
        if (!isW) {                                                                    // not water
            if (td < 0.7) bank += 1.0;                                                 // the bank, right beside it
            continue;
        }
        if (td > 0.9) continue;                                                        // another surface
        // across an edge: the other kind of face (surface / falling sheet), or another face of the falling water turned
        // away from this one (the corner of a column, the fold between a spill and the face below it). Two surface
        // pixels are never blended, so the ripples and waves on rivers stay sharp.
        bool tt = d.a > 0.5;                                                           // (top && tt can't get here)
        vec3 nt = decodeNormal(d.rg);
        float edge = (tt != top) ? 1.0 : smoothstep(0.99, 0.8, dot(nt, n));
        if (edge <= 0.0) continue;
        nSum += nt * edge;
        wSum += edge;
        // (r2: a surface takes white water only from a sheet rising above it, the foot of a fall; where the sheet drops
        //  away below it, the lip, the white of the fall used to run up onto the water above as a hard bright line)
        bool lipTap = top && dot(vT - vC, gbufferModelView[1].xyz) < 0.0;
        if (!lipTap) fMax = max(fMax, textureLod(colortex2, uv, 0.0).r * edge);
    }
    float jf = smoothstep(JOIN_RANGE, JOIN_RANGE * 0.8, dist);   // eased out toward the end of the range
    if (wSum > 0.0) {
        float b = min(1.0, 2.0 * wSum / float(TAPS)) * jf;   // 1 right at the edge, fading to 0 a third of a block in
        n = normalize(n + normalize(nSum) * b);
        data.rg = encodeNormal(n);
        foam = max(foam, fMax * 0.8 * b);
    }
    #ifdef WATER_STREAMS
    if (bank > 0.0) {
        float tm = mod(frameTimeCounter, 3600.0);
        vec3 wp = pW + cameraPosition;
        float lace = valueNoise(wp.xz * 3.1 + vec2(tm * 0.7, -tm * 0.4)) * 0.6 + valueNoise(wp.xz * 7.3 - tm * 0.9) * 0.4;
        float bf = smoothstep(0.0, 0.5, bank / float(TAPS)) * smoothstep(0.35, 0.75, lace);
        foam = max(foam, bf * 0.6 * stream * WATERFALL_FOAM * jf);
    }
    #endif
#endif
}

// The water surface seen from underneath. Looking steeply up you see the world above through a bright
// circle (Snell's window), bent by the ripples and with a faint rainbow fringe; further out the surface turns into a
// mirror of the water below (total internal reflection). With big waves, the window moves and breaks up as they
// pass over you.
vec3 renderUnderside(vec3 color, vec4 data, vec3 viewDir) {
    vec3 n = decodeNormal(data.rg);                    // points down, toward the viewer
    float cosI = clamp(dot(-viewDir, n), 0.0, 1.0);
    float skyLight = clamp((data.a - 0.6) / 0.4, 0.0, 1.0);
    // bend the view by how far the ripples tilt the surface (a flat surface doesn't shift the picture), more
    // toward the rim of the window, where light bends the most
    vec3 nFlat = mat3(gbufferModelView) * vec3(0.0, -1.0, 0.0);
    vec2 bend = (n.xy - nFlat.xy) * vec2(1.0, viewWidth / viewHeight) * (0.05 + 0.06 * (1.0 - cosI));
    vec3 above;
    above.r = texture(colortex0, clamp(texcoord + bend * 1.08, 0.001, 0.999)).r;
    above.g = texture(colortex0, clamp(texcoord + bend, 0.001, 0.999)).g;
    above.b = texture(colortex0, clamp(texcoord + bend * 0.92, 0.001, 0.999)).b;
    // the inside of the surface mirrors the water below: the same blue-green as the water around you
    vec3 Rw = mat3(gbufferModelViewInverse) * reflect(viewDir, n);
    vec3 deep = underwaterFogColor(Rw) * mix(0.5, 1.0, skyLight);
    float window = smoothstep(0.58, 0.74, cosI);       // the critical angle of water is about 48 degrees
    float fresnel = 0.02 + 0.98 * pow(1.0 - cosI, 5.0);
    vec3 through = above * (1.0 - fresnel) * 0.92 + deep * fresnel;
    vec3 result = mix(deep * 1.1, through, window);
    // a soft bright rim where the window ends
    result += getAmbientColor() * skyLight * 0.06 * smoothstep(0.5, 0.66, cosI) * (1.0 - window);
#if !defined NETHER && !defined END
    // the sun's glow through the window, spread by the ripples
    vec3 T = refract(viewDir, n, 1.333);
    if (dot(T, T) > 0.0) {
        float mu = max(dot(normalize(T), normalize(shadowLightPosition)), 0.0);
        result += getDirectLightColor() * pow(mu, 40.0) * 0.35 * skyLight * window;
    }
#endif
    return result;
}

#ifdef DISTANT_HORIZONS
vec3 dhScreenToView(vec2 uv, float depth) {
    vec4 v = dhProjectionInverse * vec4(vec3(uv, depth) * 2.0 - 1.0, 1.0);
    return v.xyz / v.w;
}

// The sea far away, beyond the normal render distance: no waves out there anyway, so a cheap version of
// renderWater: sky and cloud reflection, the dark body of the water, a hint of the sea floor in the shallows.
vec3 renderFarWater(vec3 floorColor, vec3 viewPos, vec3 floorPos, vec3 viewDir) {
    // the far sea gets waves too: a gentle, slowly drifting swell tilts the surface, so it breaks up the sky reflection
    // like the near water instead of being a flat mirror (2026-11-27: the far sea looked like plain Minecraft water).
    // The swell grows with distance so it never shimmers.
    vec3 wpos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz + cameraPosition;
    float sc = max(9.0, length(viewPos) * 0.035);
    vec2 drift = vec2(frameTimeCounter * 0.045, frameTimeCounter * 0.028);
    float h0 = valueNoise(wpos.xz / sc + drift), hx = valueNoise((wpos.xz + vec2(0.5 * sc, 0.0)) / sc + drift);
    float hz = valueNoise((wpos.xz + vec2(0.0, 0.5 * sc)) / sc + drift);
    float h1 = valueNoise(wpos.xz / (sc * 0.37) - drift * 1.6), h1x = valueNoise((wpos.xz + vec2(0.18 * sc, 0.0)) / (sc * 0.37) - drift * 1.6);
    float h1z = valueNoise((wpos.xz + vec2(0.0, 0.18 * sc)) / (sc * 0.37) - drift * 1.6);
    vec2 slope = vec2(hx - h0, hz - h0) * 0.42 + vec2(h1x - h1, h1z - h1) * 0.22;
    vec3 n = mat3(gbufferModelView) * normalize(vec3(-slope.x, 1.0, -slope.y));
    // the open sea is never a flat mirror: at low angles it reflects far less sky than flat water would, or it turns
    // into a bright band at the edge of the normal render distance
    float cosTheta = max(clamp(dot(-viewDir, n), 0.0, 1.0), 0.18);
    float fresnel = 0.02 + 0.98 * pow(1.0 - cosTheta, 5.0);
    vec3 R = reflect(viewDir, n);
    float eyeSky = eyeBrightnessSmooth.y / 240.0;
    vec4 rc = getReflectedClouds(R);                       // the same cloud reflection as the near water
    vec3 reflection = (getSkyColor(R) * rc.a + rc.rgb) * max(eyeSky, 0.3);
    float waterDepth = distance(viewPos, floorPos);
    vec3 absorb, tint; float scatterK;
    waterLook(wpos.y, absorb, tint, scatterK);
    float deep = max(wpos.y - (gbufferModelViewInverse * vec4(floorPos, 1.0)).y - cameraPosition.y, 0.0);
    float open = openSea(wpos.xz), extra = max(waterDepth - deep, 0.0);
    deep = seaDeep(deep, wpos.y, open);
    float murk = seaMurk(wpos.y, deep, deep + extra) * open;
    tint = mix(tint, seaBody(tint, deep, mat3(gbufferModelViewInverse) * n), murk);
    fresnel = max(fresnel, SEA_SKY * murk);
    vec3 body = floorColor * exp(-absorb * waterDepth) * (1.0 - murk)
              + tint * (getAmbientColor() * 2.4 + getDirectLightColor() * 0.35) * mix(1.0 - exp(-waterDepth * 0.4), 1.0, murk);
    return mix(body, reflection, fresnel);
}
#endif

#if !defined NETHER && !defined END
// The colour everything far away fades into: the sky's colour in that direction, greyed into aerial haze
// (warmer toward a low sun). Far land, the edge of the world and the sky at and below the horizon all use it,
// so the sea runs out to the horizon with no seam.
vec3 horizonHaze(vec3 viewDir, float eyeSky) {
    vec3 fogCol = getSkyColor(viewDir);
    float h = getSunHeight();
    float sunset = getSunsetFactor(h);
#if LOOK_STYLE == 1
    float night = getNightFactor(h);
    float dirY = (mat3(gbufferModelViewInverse) * viewDir).y;
    float skyLum = luminance(fogCol);

    // Keep cool slate-blue chromaticity instead of washing to flat grey
    vec3 slateBase = vec3(skyLum) * vec3(0.68, 0.80, 0.96);
    vec3 hazeCol = mix(slateBase, fogCol, 0.38 + 0.50 * sunset);
    hazeCol = mix(hazeCol, vec3(luminance(hazeCol)) * vec3(0.92, 0.96, 1.02), LOOK_FOG_DESAT) * LOOK_HAZE_TINT;

    // Brighter silvery band right along the horizon (dampened at night and in heavy rain)
    float horizonBand = 1.0 - smoothstep(0.0, 0.16, abs(dirY));
    float dayVis = (1.0 - night) * (1.0 - 0.35 * rainStrength);
    hazeCol += vec3(0.88, 0.93, 0.98) * (0.14 * skyLum + 0.035) * horizonBand * dayVis;

    // Heavier, cooler, slightly darker tone during Pacific rain
    hazeCol *= mix(vec3(1.0), vec3(0.76, 0.82, 0.88), rainStrength);
    hazeCol = mix(hazeCol, fogCol, groveK());   // Golden Grove: the far land melts into the warm sky, not slate
    return mix(vec3(0.003, 0.004, 0.006), max(hazeCol, 0.0), eyeSky);
#elif LOOK_STYLE == 3
    float night = getNightFactor(h);
    float dirY = (mat3(gbufferModelViewInverse) * viewDir).y;
    float skyLum = max(luminance(fogCol), 0.0);
    float pastel = clamp(PASTEL_AMOUNT, 0.0, 1.5);

    // Milky lavender-pink haze in clear/sunset air; fades far trees to pale lavender silhouettes
    vec3 lavenderBase = vec3(skyLum) * mix(vec3(0.90, 0.90, 1.02), vec3(0.98, 0.88, 1.08), clamp(pastel * 0.75, 0.0, 1.0));
    vec3 sunsetTint   = mix(vec3(1.0), vec3(1.06, 0.94, 0.96), sunset * clamp(pastel, 0.0, 1.2));
    vec3 hazeCol      = mix(lavenderBase, fogCol, 0.65 + 0.30 * sunset) * sunsetTint;   // sky-coloured, not milky grey
    hazeCol = mix(hazeCol, vec3(luminance(hazeCol)) * vec3(0.99, 0.95, 1.05), LOOK_FOG_DESAT) * LOOK_HAZE_TINT;

    // Soft milky horizon veil (gentle, never harsh)
    float horizonBand = 1.0 - smoothstep(0.0, 0.22, abs(dirY));
    float dayVis = (1.0 - night * 0.85) * (1.0 - 0.35 * rainStrength);
    vec3 milkyVeil = mix(vec3(0.94, 0.88, 1.02), vec3(1.04, 0.89, 0.86), sunset);
    hazeCol += milkyVeil * (0.05 * skyLum + 0.015 * clamp(pastel, 0.0, 1.2)) * horizonBand * dayVis;

    // Overcast / snowy weather: heavy soft grey-lavender fog that swallows distant ridges, never black
    float overcastLum = max(skyLum, mix(0.28, 0.045, night));
    vec3 overcastCol  = vec3(overcastLum) * vec3(0.95, 0.93, 1.03);
    hazeCol = mix(hazeCol, overcastCol, rainStrength * 0.88);

    // Pleasant cool purple cave/interior fallback instead of near-black
    vec3 interiorCol = vec3(0.010, 0.009, 0.018);
    return mix(interiorCol, max(hazeCol, 0.0), eyeSky);
#else
    vec3 hazeCol = mix(vec3(luminance(fogCol)) * vec3(0.74, 0.84, 0.96), fogCol, 0.30 + 0.60 * sunset);
    hazeCol = mix(hazeCol, vec3(luminance(hazeCol)) * vec3(0.94, 0.97, 1.01), LOOK_FOG_DESAT) * LOOK_HAZE_TINT;
    return mix(vec3(0.004, 0.005, 0.007), hazeCol, eyeSky);
#endif
}

#if LOOK_STYLE == 1 && !defined NETHER && !defined END
vec3 pnwAtmosphere(vec3 color, vec3 worldPos, vec3 viewDir, float dist, float eyeSky, float h, float sunset) {
    // 3 cheap valueNoise(vec2) lookups total; Y is folded into nWisp for free horizontal layering
    vec2 wind1 = vec2(frameTimeCounter * 0.0045,  frameTimeCounter * 0.0020);
    vec2 wind2 = vec2(-frameTimeCounter * 0.0090, frameTimeCounter * 0.0055);
    float nBank   = valueNoise(worldPos.xz * 0.0040 + wind1);
    float nWisp   = valueNoise(worldPos.xz * 0.0130 + vec2(worldPos.y * 0.032, -worldPos.y * 0.020) + wind2);
    float nMarine = valueNoise(worldPos.xz * 0.0026 + wind1 * 0.65);

    // Smooth diurnal marine-layer curve: peaks at dawn/morning (23000..2000), clears by afternoon
    float tDay = mod(float(worldTime) + 1500.0, 24000.0);
    float morning = smoothstep(0.0, 1800.0, tDay) * (1.0 - smoothstep(2600.0, 6800.0, tDay));

    vec3 farHazeCol = horizonHaze(viewDir, eyeSky);
    float ambLum = luminance(getAmbientColor());
    vec3 dirCol = getDirectLightColor();
    float outdoor = smoothstep(0.05, 0.35, eyeSky);

    // --- 1) Marine layer: low, flat, brighter fog bank far out over open water / low coasts (Y < ~75) ---
    float marineTop = 75.0 + (nMarine - 0.5) * 6.0 + 4.0 * rainStrength;
    float inMarineY = 1.0 - smoothstep(63.5, marineTop, worldPos.y);
    float camLow = 1.0 - smoothstep(66.0, 115.0, cameraPosition.y);
    float marineHeightW = inMarineY * (0.48 + 0.52 * camLow);
    float marineDist = smoothstep(mix(70.0, 28.0, rainStrength), mix(280.0, 110.0, rainStrength), dist);
    float marinePatch = mix(0.65, 1.0, smoothstep(0.22, 0.78, nMarine));
    float marineStrength = (0.10 + 0.52 * morning + 0.42 * rainStrength) * VALLEY_MIST * LOOK_MIST_MUL;
    float marine = clamp(marineDist * marineHeightW * marinePatch * (1.0 - exp(-dist * 0.0045 * marineStrength)), 0.0, 0.86);

    vec3 marineCol = (vec3(ambLum) * vec3(0.86, 0.92, 0.99) * 1.45 + dirCol * 0.07) * LOOK_MIST_TINT;
    marineCol = mix(marineCol, farHazeCol, smoothstep(220.0, 620.0, dist));
    marineCol = mix(vec3(0.003, 0.004, 0.006), max(marineCol, 0.0), eyeSky);

    // --- 2) Patchy mid-slope cloud bands (Y 95-170), high ceiling & valley pockets ---
    float yDrop = 14.0 * rainStrength;
    float yWave = worldPos.y + (nBank - 0.5) * 34.0 + yDrop;
    float bandLow  = smoothstep(LOOK_CLOUD_Y_LOW - 16.0, LOOK_CLOUD_Y_LOW + 20.0, yWave);
    float bandHigh = 1.0 - smoothstep(LOOK_CLOUD_Y_HIGH - 18.0, LOOK_CLOUD_Y_HIGH + 34.0, yWave);
    float slopeBand = bandLow * bandHigh;

    // Peaks above the band either poke through clear gaps or vanish into the overcast ceiling
    float peakCeiling = smoothstep(LOOK_CLOUD_Y_HIGH + 12.0 - yDrop, LOOK_CLOUD_Y_HIGH + 90.0 - yDrop, worldPos.y)
                      * smoothstep(0.28 - 0.18 * rainStrength, 0.76 - 0.12 * rainStrength, nBank);

    // Torn wisps with clear gaps between bands
    float wispField = nBank * 0.62 + nWisp * 0.38;
    float wispPatch = smoothstep(0.42 - 0.14 * rainStrength, 0.80 - 0.10 * rainStrength, wispField);

    // Patchy valley pocket wisps (forested hollows Y 68-105, morning & rain only)
    float valleyY = smoothstep(64.0, 74.0, worldPos.y) * (1.0 - smoothstep(88.0, 110.0, worldPos.y));
    float valleyPatch = smoothstep(0.50 - 0.12 * rainStrength, 0.82, nWisp * 0.60 + nBank * 0.40);
    float valleyWisp = valleyY * valleyPatch * (0.20 + 0.55 * morning + 0.55 * rainStrength) * LOOK_FOREST_FOG;

    // Keep foreground clear unless the player climbs directly into the cloud band
    float camInBand = smoothstep(LOOK_CLOUD_Y_LOW, LOOK_CLOUD_Y_LOW + 25.0, cameraPosition.y)
                    * (1.0 - smoothstep(LOOK_CLOUD_Y_HIGH - 10.0, LOOK_CLOUD_Y_HIGH + 35.0, cameraPosition.y));
    float cloudDist = smoothstep(mix(64.0, 40.0, camInBand), mix(180.0, 120.0, camInBand), dist);   // never right in your face

    float cloudDensity = (slopeBand * wispPatch * 0.88 + peakCeiling * 0.65 + valleyWisp * 0.55)
                       * LOOK_CLOUD_MUL * (1.0 + 0.65 * rainStrength);
    float slopeCloud = (1.0 - exp(-dist * 0.0085 * cloudDensity)) * cloudDist * 0.55;   // wisps you see the forest through, not a wall

    vec3 cloudCol = vec3(ambLum) * vec3(0.92, 0.96, 1.02) * 1.30 + dirCol * (0.10 + 0.08 * sunset);
    cloudCol *= mix(vec3(1.0), vec3(0.80, 0.85, 0.91), rainStrength);
    cloudCol = mix(cloudCol, farHazeCol, smoothstep(320.0, 760.0, dist) * 0.75);
    cloudCol = mix(vec3(0.003, 0.004, 0.006), max(cloudCol, 0.0), max(eyeSky, 0.45));

    // --- 3) Layered ridge aerial perspective (clear near field, darker blue-slate mid ridges -> pale slate far) ---
    float hazeStart = mix(LOOK_HAZE_START, 24.0, rainStrength);
    float dHaze = max(dist - hazeStart, 0.0);
    float hazeOnset = smoothstep(0.0, 45.0, dHaze);

    // Humid valley air is denser than high ridge crests, separating stacked ridges
    float avgAlt = max(0.5 * (cameraPosition.y + worldPos.y) - 63.0, 0.0);
    float altDensity = 0.55 + 0.45 * exp(-avgAlt * 0.011);

    float baseDensity = (0.0026 + 0.0018 * sunset + 0.0052 * rainStrength) * FOG_DENSITY * LOOK_HAZE_MUL;
    float haze = (1.0 - exp(-dHaze * baseDensity * altDensity)) * hazeOnset;

    // Two-stage colour: darker steel-blue on mid ridges so forests stay dark silhouettes,
    // stepping lighter toward pale silvery-slate on far ridges
    vec3 ridgeBlue = farHazeCol * mix(vec3(0.62, 0.74, 0.92), vec3(0.84, 0.82, 0.86), sunset);
    vec3 aerialCol = mix(ridgeBlue, farHazeCol, smoothstep(140.0, 520.0, dist));

    // Composite: marine bank -> patchy slope wisps -> layered aerial perspective
    // (slightly reduce aerial darkening over bright clouds so wisps stay luminous)
    color = mix(color, marineCol, marine * eyeSky);
    color = mix(color, cloudCol, slopeCloud * outdoor);
    color = mix(color, aerialCol, haze * (1.0 - 0.30 * slopeCloud) * eyeSky);

    return color;
}
#endif

#if OLD_HALLS > 0 && !defined NETHER && !defined END
// Soft patchy low mist hugging floors and water (thickest below 1 block, capped around 30% at 15 blocks).
vec3 hallMist(vec3 color, vec3 viewPos, vec3 viewDir, float dist, vec4 data, bool isWater, float upSurf, float hall) {
    vec3 pW = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
    vec3 worldPos = pW + cameraPosition;
    float camFloor = cameraPosition.y - 1.62;
    float floorY = camFloor;

    // floors and water: their own height; walls and figures: the floor you stand on
    if ((isWater && data.a > 0.5) || upSurf > 0.70) floorY = min(worldPos.y, camFloor + 1.5);

    float y0 = cameraPosition.y - floorY;
    float y1 = worldPos.y - floorY;
    const float K = 2.2;
    const float BAND = 1.6;
    float a = clamp(min(y0, y1), 0.0, BAND);
    float b = clamp(max(y0, y1), 0.0, BAND);
    float avg = 0.0;
    if (b > a + 1e-4) {
        float dy = abs(y1 - y0);
        if (dy < 0.05) {
            avg = exp(-K * 0.5 * (a + b)) * smoothstep(-0.4, 0.0, 0.5 * (y0 + y1));
        } else {
            avg = (exp(-K * a) - exp(-K * b)) / (K * dy);
        }
    } else if (abs(y1 - y0) < 0.05 && y0 >= -0.4 && y0 < BAND) {
        avg = exp(-K * max(y0, 0.0)) * smoothstep(-0.4, 0.0, y0);
    }
    float mistPath = dist * clamp(avg, 0.0, 1.0);
    if (mistPath <= 0.01) return color;

    vec3 wDir = mat3(gbufferModelViewInverse) * viewDir;
    float tm = mod(frameTimeCounter, 3600.0);
    vec3 pA = cameraPosition + wDir * min(dist * 0.70, 28.0);
    float n1 = valueNoise(pA.xz * 0.20 + vec2(tm * 0.045, -tm * 0.025) + pA.y * 0.08);
    float wisp = mix(0.22, 1.25, smoothstep(0.22, 0.80, n1));

    float distGrow = smoothstep(1.6, 8.5, dist);
    float rawAmt = (1.0 - exp(-mistPath * 0.095 * wisp)) * distGrow;
    float maxHide = mix(0.10, 0.17, smoothstep(15.0, 32.0, dist));
    float amt = min(rawAmt * 0.20, maxHide) * hall;
    if (amt <= 0.001) return color;

    float eyeSky = eyeBrightnessSmooth.y / 240.0;
    float eyeBlock = eyeBrightnessSmooth.x / 240.0;
    vec3 coolMist = vec3(0.060, 0.088, 0.135)
                  + getAmbientColor() * vec3(0.14, 0.20, 0.30) * (eyeSky * eyeSky * 0.50 + 0.05);
    // warm where it lies over lamp-lit stone, and close by when you stand at a lamp
    float warmScene = smoothstep(0.03, 0.24, color.r - max(color.g * 0.72, color.b))
                    * smoothstep(0.05, 0.24, luminance(color));
    float warmCam = smoothstep(0.85, 0.96, eyeBlock) * (1.0 - smoothstep(4.0, 16.0, dist));
    float warmAmt = clamp(max(warmScene, warmCam * 0.75), 0.0, 1.0);
    vec3 warmMist = vec3(0.30, 0.150, 0.055);
    vec3 mistCol = mix(coolMist, warmMist, warmAmt * 0.82);
    return mix(color, mistCol, amt);
}

// World-fixed columns of dusty light for underground rooms. Each is a slightly tilted round column, one per cell of
// a grid: the line of sight is walked cell by cell and its path through a column added up exactly, so there is no grain.
float shaftSum(float a, float s) {   // the integral of (a - s*s)^2
    return s * (a * a + s * s * (s * s * 0.2 - a * 0.6666667));
}

vec3 hallShafts(vec3 viewDir, float hitDist, float hall) {
    float eyeSky = eyeBrightnessSmooth.y / 240.0;
    float enclosed = 1.0 - smoothstep(0.35, 0.85, eyeSky);
    float maxD = min(hitDist, 48.0);
    const float T0 = 1.2;
    if (enclosed <= 0.001 || maxD <= T0 + 0.4) return vec3(0.0);

    vec3 wDir = normalize(mat3(gbufferModelViewInverse) * viewDir);
    const float CELL = 11.0;
    const float WRAP = 1408.0;   // 11 * 128: keeps horizontal coords small while matching cell grid
    const vec2 TILT = vec2(0.18, 0.11);

    // in the tilted frame the columns stand upright: the sight line is a straight 2D line q0 + t * v
    vec3 base = vec3(mod(cameraPosition.x, WRAP), cameraPosition.y, mod(cameraPosition.z, WRAP));
    vec2 q0 = base.xz - base.y * TILT;
    vec2 v = wDir.xz - wDir.y * TILT;
    v = mix(vec2(1e-4), v, step(vec2(1e-4), abs(v)));
    vec2 dirSign = sign(v);
    vec2 cell = floor((q0 + v * T0) / CELL);
    vec2 tNext = ((cell + max(dirSign, 0.0)) * CELL - q0) / v;
    vec2 tStep = CELL / abs(v);
    float v2 = dot(v, v);
    float tm = mod(frameTimeCounter, 3600.0);

    float acc = 0.0;
    float tIn = T0;
    for (int i = 0; i < 11; i++) {
        vec2 cellId = mod(cell, 128.0);
        float h = hash12(cellId + vec2(17.3, 41.9));
        if (h < 0.36) {
            vec2 center = cell * CELL + vec2(3.0 + hash12(cellId + vec2(53.1, 11.7)) * 5.0,
                                             3.0 + hash12(cellId + vec2(91.7, 29.3)) * 5.0);
            float radius = 1.10 + hash12(cellId + vec2(7.7, 83.1)) * 1.00;
            float tc = dot(center - q0, v) / v2;           // closest approach
            vec2 off = (q0 + v * tc - center) / radius;
            float a = 1.0 - dot(off, off);
            if (a > 0.0) {
                float k = sqrt(v2) / radius;
                float L = sqrt(a);
                float s0 = clamp((T0 - tc) * k, -L, L);
                float s1 = clamp((maxD - tc) * k, -L, L);
                if (s1 > s0) {
                    float len = (shaftSum(a, s1) - shaftSum(a, s0)) / k;
                    float t = tc + 0.5 * (s0 + s1) / k;     // middle of the lit part
                    vec3 wp = base + wDir * t;
                    float wisp = valueNoise(vec2(dot(wp.xz, vec2(0.68, 0.73)) * 0.42 + tm * 0.07,
                                                 wp.y * 0.26 + tm * 0.045) + h * 19.0);
                    float heightFade = smoothstep(cameraPosition.y - 3.0, cameraPosition.y + 7.0, wp.y) * 0.75 + 0.25;
                    float distFade = smoothstep(1.5, 5.5, t) * (1.0 - smoothstep(36.0, 48.0, t));
                    float varS = 0.62 + 0.38 * fract(h * 17.3);
                    acc += len * (0.50 + 0.62 * wisp) * heightFade * distFade * varS;
                }
            }
        }
        // on to the next cell the line crosses
        tIn = min(tNext.x, tNext.y);
        if (tIn >= maxD) break;
        if (tNext.x < tNext.y) { cell.x += dirSign.x; tNext.x += tStep.x; }
        else { cell.y += dirSign.y; tNext.y += tStep.y; }
    }
    if (acc <= 1e-4) return vec3(0.0);
    float softAcc = acc / (1.0 + acc * 0.55);
    return vec3(0.100, 0.130, 0.180) * (softAcc * enclosed * hall);
}
#endif
#endif

void main() {
    float depth0 = texture(depthtex0, texcoord).r;
#ifdef HAS_FALL_MIST
    outMist = vec4(0.0);
#endif
    // the picture can be wobbled a little: gently under water, and by the hot air above nearby lava
    vec2 colorUV = texcoord;
#ifdef UNDERWATER_WOBBLE
    if (isEyeInWater == 1) {
        float tw = frameTimeCounter;
        colorUV += vec2(sin(texcoord.y * 9.0 + tw * 1.6) + 0.5 * sin(texcoord.y * 23.0 - tw * 2.3),
                        cos(texcoord.x * 7.0 + tw * 1.3) + 0.5 * cos(texcoord.x * 19.0 + tw * 2.1)) * 0.0012;
    }
#endif
#ifdef HAS_HEAT
    vec4 upS = screenUp(texcoord);
#endif
#ifdef HEAT_SHIMMER
    if (isEyeInWater == 0 && depth0 >= 0.56) {
        vec3 hv = screenToView(texcoord, depth0);
        colorUV = heatShimmer(texcoord, colorUV, depth0, depth0 >= 1.0 ? 1e4 : length(hv), mat3(gbufferModelViewInverse) * normalize(hv), upS);
    }
#endif
    colorUV = clamp(colorUV, 0.0005, 0.9995);
    vec3 color = texture(colortex0, colorUV).rgb;
    if (any(isnan(color)) || any(isinf(color))) color = vec3(0.0);
    vec4 data = texture(colortex1, texcoord);

    vec3 viewPos = screenToView(texcoord, depth0);
    bool farLand = false;   // a Distant Horizons pixel (only where no normal terrain was drawn)
#ifdef DISTANT_HORIZONS
    if (depth0 >= 1.0) {
        float dh0 = texture(dhDepthTex0, texcoord).r;
        if (dh0 < 1.0) {
            farLand = true;
            viewPos = dhScreenToView(texcoord, dh0);
            data = vec4(0.0);   // nothing from the normal water pass belongs to this pixel
            float dh1 = texture(dhDepthTex1, texcoord).r;
            // (the wave mod flips isEyeInWater as waves pass your head while you swim: keep painting the far sea
            //  whenever your eyes are above sea level, or it flickers to the bare sea floor)
            if (isEyeInWater == 0 || cameraPosition.y > 62.6) {
                if (dh1 > dh0) color = renderFarWater(color, viewPos, dhScreenToView(texcoord, dh1), normalize(viewPos));
            #if !defined NETHER && !defined END
                else {
                    // far sea bed with no water drawn in front of it: you look in under the edge of the far sea, through a
                    // hole where nothing is built yet (chunks still loading, or sea nobody has sailed). Put the sea there.
                    const float SEA = 62.889;
                    vec3 bed = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
                    float down = cameraPosition.y - SEA;
                    if (down > 0.2 && bed.y < -down - 0.6 && bed.y + cameraPosition.y > 16.0) {   // (lower than any sea bed: a pit)
                        vec3 floorPos = viewPos;
                        viewPos *= down / -bed.y;
                        color = renderFarWater(color, viewPos, floorPos, normalize(viewPos));
                    }
                }
            #endif
            }
        }
    }
#endif
    float dist = length(viewPos);
    vec3 viewDir = normalize(viewPos);
#if OLD_HALLS > 0 && !defined NETHER && !defined END
    // Uniform control flow for view-position derivatives used to detect floors
    float hallMain = hallAmount();
    float hallUpSurf = 0.0;
    if (hallMain > 0.0) {
        vec3 dVx = dFdx(viewPos);
        vec3 dVy = dFdy(viewPos);
        if (abs(dVx.z) < 0.75 && abs(dVy.z) < 0.75) {
            vec3 sN = cross(dVx, dVy);
            float sLen2 = dot(sN, sN);
            if (sLen2 > 1e-12) hallUpSurf = (mat3(gbufferModelViewInverse) * (sN * inversesqrt(sLen2))).y;
        }
    }
#endif

    // depth0 < 0.56 is the player's hand, which is never water
    bool isWater = data.a > 0.1 && depth0 >= 0.56;

#ifdef LIGHT_PILLARS
    // light pillars (final.glsl): how much brighter this pixel is than anything lit at night, so only lamps,
    // lanterns, glowstone and fires count (torch-lit snow right beside them stays under ~2.2; their own bright pixels
    // are 3-10). Not the sky, the moon or the northern lights, not water, and nothing within ~16 blocks (a pillar is
    // something you see over a far village, not over the lantern next to you). Kept in the alpha channel, which
    // final.glsl reads from the small mipmap levels. Taken before the haze, from the light's own brightness.
    float pillarSrc = 0.0;
    if (pillarAmount() > 0.001 && depth0 >= 0.56 && (depth0 < 1.0 || farLand) && !isWater) {
        pillarSrc = clamp(luminance(color) - 2.4 * max(TORCH_BRIGHTNESS, 1.0), 0.0, 4.0) * smoothstep(14.0, 32.0, dist);
    }
#endif

#ifdef WORLD_OUTLINE
    // soft dark outlines where a block edge stands in front of something further away (silhouettes and
    // corners), within 64 blocks. Four depth taps; distances compared relative to depth so it scales.
    if (depth0 < 1.0 && depth0 >= 0.56 && !isWater && !farLand) {
        vec2 px = 1.0 / vec2(viewWidth, viewHeight);
        float zc = -viewPos.z;
        float zs[4] = float[4](
            -screenToView(texcoord + vec2(px.x, 0.0), texture(depthtex0, texcoord + vec2(px.x, 0.0)).r).z,
            -screenToView(texcoord - vec2(px.x, 0.0), texture(depthtex0, texcoord - vec2(px.x, 0.0)).r).z,
            -screenToView(texcoord + vec2(0.0, px.y), texture(depthtex0, texcoord + vec2(0.0, px.y)).r).z,
            -screenToView(texcoord - vec2(0.0, px.y), texture(depthtex0, texcoord - vec2(0.0, px.y)).r).z);
        float edge = 0.0;
        for (int i = 0; i < 4; i++) edge += clamp((zs[i] - zc) / (zc * 0.06 + 0.15) - 0.5, 0.0, 1.0);
        edge = clamp(edge * 0.5, 0.0, 1.0) * (1.0 - smoothstep(32.0, 64.0, zc));
        color *= 1.0 - edge * 0.38 * WORLD_OUTLINE_STRENGTH;
    }
#endif

    vec4 extra = isWater ? texture(colortex2, texcoord) : vec4(0.0);   // (v1.8.5: only water reads it)
    bool fromBelow = data.a > 0.5 && isEyeInWater == 1 && !farLand;   // the wave mod moves isEyeInWater with the waves
    if (isWater && fromBelow && isEyeInWater != 2) {
        color = renderUnderside(color, data, viewDir);
    } else if (isWater && isEyeInWater == 0) {
        float stream = 0.0;
    #ifdef WATER_STREAMS
        if (extra.a > 0.5 && data.a > 0.5) stream = clamp((extra.a - 0.51) / 0.49, 0.0, 1.0);
    #endif
        vec4 fall = vec4(0.0);
        vec2 mist = vec2(0.0);
        if (data.a > 0.5) fall.x = extra.g;                          // mist where a fall lands
        else if (extra.a > 0.5) {
            // a falling sheet: glassy over the lip, white as it falls, thin at its edges, boiling at its foot
            if (dist < 96.0) fall = fallShape(data, viewPos, dist, extra.g, extra.r, mist);
            else fall = vec4(1.5, 0.0, 0.0, extra.g);
        #ifdef HAS_FALL_MIST
            if (mist.x > 0.0 && dist < 96.0) {
                float sky = clamp((data.a - 0.15) / 0.3, 0.0, 1.0);
                float blM = waterB(data).x;
                vec3 lit = getAmbientColor() * sky * 1.05 + getDirectLightColor() * sky * sky * 0.14 + getTorchLight(blM) * 0.3 + waterMinLight(sky);
            #if OLD_HALLS > 0 && !defined NETHER && !defined END
                if (hallMain > 0.0) {
                    vec3 hwTorchM = HALL_FIRE * (luminance(getTorchLight(blM)) * 0.3 * hallReach(blM));
                    vec3 hwMinM = vec3(0.006, 0.010, 0.018) + nightVision * vec3(0.25);
                    vec3 hallLitM = (getAmbientColor() * sky * 1.05 + getDirectLightColor() * sky * sky * 0.14 + hwTorchM + hwMinM) * 0.50;
                    lit = mix(lit, hallLitM, hallMain);
                }
            #endif
                float m = clamp(mist.x, 0.0, 1.0) * (1.0 - smoothstep(80.0, 96.0, dist));
                outMist = vec4(m, m * dist / 128.0, m * clamp(mist.y / 64.0 + 0.5, 0.0, 1.0), m * clamp(luminance(lit) / 4.0, 0.0, 1.0));
            }
        #endif
        }
    #if WATER_JOINS > 0
        if (extra.a > 0.5 && dist < 64.0) waterJoins(data, extra.r, viewPos, depth0, dist, stream);
    #endif
        color = renderWater(color, data, depth0, viewPos, viewDir, dist, extra.r, stream, fall, extra.a > 0.5 ? 0.0 : extra.a / 0.49 * 8.0);
    }
#ifdef WATERFALL_SHEET
    else if (isWater && isEyeInWater == 1 && data.a <= 0.5 && extra.r > 0.0) {
        // a fall seen from under the water: its white water, softly (v1.8.5: falls only leave a faint colour in the
        // gbuffer now, and nothing else shaded them from below)
        float skyUW = clamp((data.a - 0.15) / 0.3, 0.0, 1.0);
        vec3 foamUW = vec3(0.84, 0.89, 0.92) * (getAmbientColor() * skyUW * skyUW + getTorchLight(waterB(data).x) * 0.3 + waterMinLight(skyUW));
    #if OLD_HALLS > 0 && !defined NETHER && !defined END
        if (hallMain > 0.0) foamUW *= mix(vec3(1.0), vec3(0.32, 0.42, 0.40), hallMain);
    #endif
        color = mix(color, foamUW, clamp(extra.r, 0.0, 1.0) * 0.6);
    }
#endif

#ifdef WATER_HOLE_DEBUG
    // a surface under the sea level, seen from above it, with no water drawn over it = a hole in the water
    {
        vec3 wpD = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz + cameraPosition;
        if (!isWater && depth0 < 1.0 && !farLand && isEyeInWater == 0 && cameraPosition.y > 63.0
            && wpD.y < 62.8 && wpD.y > 45.0 && dist < 96.0) color = vec3(4.0, 0.0, 4.0);
    }
#endif
    if (isEyeInWater == 1) {
        // underwater: clear blue-green water. Red fades first, so things turn teal then blue with distance.
        // Clear enough to see a sea monster coming ~20 blocks off; the near few blocks stay crisp.
        vec3 playerDirU = mat3(gbufferModelViewInverse) * viewDir;
        float uwK = UNDERWATER_FOG / WATER_CLARITY;
    #if defined UNDERWATER_CAUSTICS && !defined NETHER && !defined END
        if (depth0 < 1.0 && depth0 >= 0.56 && !isWater && !farLand)
            color *= 1.0 + underwaterCaustics(playerDirU * dist, dist);
    #endif
        vec3 transmit = exp(-vec3(0.24, 0.065, 0.055) * dist * uwK);
        color = color * transmit + underwaterFogColor(playerDirU) * (1.0 - exp(-dist * 0.075 * uwK));
    #if defined UNDERWATER_GODRAYS && !defined NETHER && !defined END
        color += underwaterRays(playerDirU, depth0 < 0.56 ? 0.0 : dist, ign(gl_FragCoord.xy), uwK);
    #endif
    } else if (isEyeInWater == 2) {
        color = mix(color, vec3(1.2, 0.35, 0.05), 1.0 - exp(-dist * 0.8));
    } else if (depth0 < 1.0 || farLand) {
        // atmospheric haze; a little thicker at sunrise/sunset and in rain
        float eyeSky = eyeBrightnessSmooth.y / 240.0;
        vec3 fogCol = getSkyColor(viewDir);
    #if !defined NETHER && !defined END
        float h = getSunHeight();
        float sunset = getSunsetFactor(h);
        vec3 worldPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz + cameraPosition;

        float gk = groveK();
        vec3 unhazed = color;
        if (gk < 0.995) {
    #if OLD_HALLS > 0
        if (hallMain * (1.0 - smoothstep(0.15, 0.85, eyeSky)) < 0.995) {   // no open-air haze deep in Old Halls
    #endif
    #if LOOK_STYLE == 1
        color = pnwAtmosphere(color, worldPos, viewDir, dist, eyeSky, h, sunset);
    #else
        // aerial perspective: distant land fades into blue-lavender haze,
        // glowing warm when you look toward a low sun
        vec3 hazeCol = horizonHaze(viewDir, eyeSky);
        // clear for the first ~40 blocks, then a thick sea haze: far islands fade into it
        float density = (0.0042 + 0.0030 * sunset + 0.008 * rainStrength) * FOG_DENSITY * LOOK_HAZE_MUL;
        float haze = 1.0 - exp(-max(dist - LOOK_HAZE_START, 0.0) * density);

        // valley mist: thick and low near sea level, strongest in the morning
        float morning = (worldTime > 22500 || worldTime < 2500) ? 1.0 : 0.0;
        // the islands all sit right on sea level, so the mist is light by day and only thick on mornings and in rain
        float forestFogBoost = (0.45 + 0.55 * clamp(rainStrength + (1.0 - smoothstep(0.05, 0.45, h)), 0.0, 1.0)) * LOOK_FOREST_FOG;
        float mistAmount = (0.03 + 0.45 * morning + rainStrength * 0.5 + forestFogBoost) * VALLEY_MIST * LOOK_MIST_MUL;
        const float mistFalloff = 0.06;
        float y0 = cameraPosition.y - 62.0, y1 = worldPos.y - 62.0;
        float dy = y1 - y0;
        float avgMist = abs(dy) < 0.5
            ? exp(-mistFalloff * max(y0, 0.0))
            : (exp(-mistFalloff * max(y0, 0.0)) - exp(-mistFalloff * max(y1, 0.0))) / (mistFalloff * dy);
        float mist = (1.0 - exp(-dist * clamp(avgMist, 0.0, 1.0) * 0.014 * mistAmount)) * 0.85;
        vec3 mistCol = (vec3(luminance(getAmbientColor())) * vec3(0.82, 0.90, 1.0) * 1.4 + getDirectLightColor() * 0.06) * LOOK_MIST_TINT;

        mistCol = mix(mistCol, hazeCol, 0.55);   // mist takes the sky's colour instead of plain grey
        mistCol = mix(vec3(0.004, 0.005, 0.007), mistCol, eyeSky);
        // only out under the open sky: a glass dome under the lake, a house or a cave (little sky light) stays clear,
        // or the low valley mist fills it like water. 2026-11-27.
        color = mix(color, mistCol, mist * eyeSky * smoothstep(0.55, 0.95, eyeSky));
        // mountain cloud: the peaks (Mount Ashen, the mainland ranges) sit in a layer of low cloud.
        // Thicker the higher the ground, and you're inside it when you climb up there.
        float hiP = smoothstep(LOOK_CLOUD_Y_LOW, LOOK_CLOUD_Y_HIGH, worldPos.y), hiC = smoothstep(LOOK_CLOUD_Y_LOW, LOOK_CLOUD_Y_HIGH, cameraPosition.y);
        float peakCloud = 1.0 - exp(-dist * 0.010 * LOOK_CLOUD_MUL * max(hiP, 0.6 * hiC) * (1.0 + rainStrength));
        vec3 cloudCol = mix(vec3(0.004, 0.005, 0.007), vec3(luminance(getAmbientColor())) * vec3(0.90, 0.94, 1.0) * 1.5 + getDirectLightColor() * 0.10, max(eyeSky, 0.5));
        color = mix(color, cloudCol, peakCloud * 0.9);
        color = mix(color, hazeCol, haze);
    #endif
    #if OLD_HALLS > 0
        }
    #endif
        }
        if (gk > 0.0) {
            // Golden Grove, instead of the open-air haze: thin gold air, thick toward the sun and clear away from it
            float toSun = pow(max(dot(viewDir, normalize(sunPosition)), 0.0), 4.0);
            float hi = groveHigh(h);
            float amount = (1.0 - exp(-max(dist - mix(45.0, 12.0, hi), 0.0) * (0.0012 + 0.0105 * toSun) * mix(1.0, 0.4, hi))) * (0.36 + 0.32 * toSun);
            vec3 air = mix(vec3(0.30, 0.26, 0.17), vec3(0.52, 0.49, 0.34), hi)
                     + mix(vec3(1.18, 0.78, 0.40), vec3(0.60, 0.52, 0.36), hi) * toSun;
            air *= smoothstep(-0.14, 0.10, h) * eyeSky * smoothstep(0.30, 0.85, eyeSky);
            color = mix(color, mix(unhazed, air, amount * smoothstep(0.02, 0.20, eyeSky)), gk);
        }
        // the edge of the loaded world: measured flat (chunks load in a square, not a sphere) and faded
        // into the sky colour behind it, so the end of the render distance melts into the horizon
        float flatDist = length(worldPos.xz - cameraPosition.xz);
    #ifdef DISTANT_HORIZONS
        // with Distant Horizons the world ends much further out: start the fade sooner and make it long and soft,
        // so the far islands sink into the sea haze instead of stopping at a line
        // Does Distant Horizons have far land behind this pixel? If not (it builds its far views slowly, so in a new
        // area there often isn't any yet), the world really ends at the normal render distance: fade out there.
        // just after a teleport Distant Horizons' far land is still placed for the old position: don't trust it
        float settle = smoothstep(0.03, 0.25, hearthSettle);
        // Is Distant Horizons' far land built here? Decided for the whole frame (per pixel, an island seen against the
        // sky came out in stripes, 2026-11-27) - and remembered from frame to frame in colortex3, which composite1
        // keeps up: it comes on within half a second and goes off only after several, so looking up or down or moving
        // no longer flips the whole distance between clear and grey fog every frame (Si, 2026-11-29: "flickers like fog").
        float dhOn = texelFetch(colortex3, ivec2(0), 0).r;
        if (farLand) dhOn = 1.0;
        dhOn *= 1.0 - smoothstep(0.25, 0.5, settle);
        float edgeD = max(float(dhRenderDistance), far);
        float borderD = smoothstep(edgeD * (EDGE_FOG_START - 0.2), edgeD * 0.95, flatDist);
        float borderV = smoothstep(far * EDGE_FOG_START, far * 0.97, flatDist);
        float border = mix(borderV, borderD, dhOn);
    #else
        float edge = far;
        float border = smoothstep(edge * EDGE_FOG_START, edge * 0.97, flatDist);
    #endif
        color = mix(color, horizonHaze(viewDir, max(eyeSky, 0.35)), border * border * (3.0 - 2.0 * border));
    #ifdef DISTANT_HORIZONS
        if (farLand) color = mix(color, horizonHaze(viewDir, max(eyeSky, 0.35)), settle);   // hide misplaced far land, then fade it back in
    #endif
    #if OLD_HALLS > 0
        if (hallMain > 0.0 && depth0 >= 0.56 && !farLand) {
            color = hallMist(color, viewPos, viewDir, dist, data, isWater, hallUpSurf, hallMain);
            color += hallShafts(viewDir, dist, hallMain);
        }
    #endif
    #else
        float density = 0.006 * FOG_DENSITY;
        float haze = 1.0 - exp(-dist * density);
        float border = smoothstep(far * 0.55, far, dist);
        color = mix(color, fogCol, max(haze, border * border));
    #endif
    }
#ifdef NETHER
    else color = getSkyColor(viewDir);   // open sky: the colour fully hazed land has, or it stands out as a bright flat patch
#endif

#if !defined NETHER && !defined END
    if (depth0 >= 1.0 && !farLand && isEyeInWater == 0) {
        // the sky near and below the horizon: the same haze the far sea fades into, so there's no line where the
        // world ends (and no strip of blue sky showing under the horizon behind the last chunks)
        vec3 wDir = normalize(mat3(gbufferModelViewInverse) * viewDir);
        float dirY = wDir.y;
        float eyeSkyS = eyeBrightnessSmooth.y / 240.0;
    #if LOOK_STYLE == 1
        float hSky = getSunHeight();
        float nightS = getNightFactor(hSky);
        float sunsetS = getSunsetFactor(hSky);
        vec2 skyUv = wDir.xz / (max(dirY, 0.0) + 0.28);
        float skyNoise = valueNoise(skyUv * 1.15 + vec2(frameTimeCounter * 0.008, frameTimeCounter * 0.003));
        float deckMask = smoothstep(0.02, 0.32, dirY);
        // Clear days: patchy slate deck leaving pale blue breaks; rain: solid darker ceiling
        float deckCover = mix(smoothstep(0.22, 0.82, skyNoise) * 0.62 + 0.20, 0.92, rainStrength);
        float skyLumS = luminance(color);
        vec3 slateDeck = vec3(skyLumS) * mix(vec3(0.76, 0.85, 0.98), vec3(0.60, 0.68, 0.78), rainStrength);
        slateDeck = mix(slateDeck, color, 0.25 + 0.45 * sunsetS);
        color = mix(color, slateDeck, deckMask * deckCover * (1.0 - nightS * 0.85));
    #endif
        color = mix(color, horizonHaze(viewDir, max(eyeSkyS, 0.35)), smoothstep(0.12, -0.02, dirY) * HORIZON_HAZE);
    }
#endif
#if defined LAVA_AIR || defined EMBERS
    // under ground, around lava and fire: warm light on what's near, haze, light rising, sparks (lib/heat.glsl)
    float underA = airUnder();
    if (underA > 0.001 && isEyeInWater == 0 && depth0 >= 0.56) {
        vec3 ray = mat3(gbufferModelViewInverse) * viewDir;
        float airDist = depth0 >= 1.0 && !farLand ? 80.0 : dist;
    #ifdef LAVA_AIR
        if (depth0 < 1.0) color = heatWarmth(color, texcoord, airDist, ray, underA);
        color = heatHaze(color, texcoord, airDist, ray, upS, underA);
        color += heatShafts(texcoord, airDist, ray, upS, underA);
    #endif
    #ifdef EMBERS
        color += heatEmbers(texcoord, airDist, ray, upS, underA);
    #endif
    }
#endif
    if (isEyeInWater == 0) color += texture(colortex5, texcoord).rgb;   // over the painted water and the haze
#if defined BLIZZARDS && !defined NETHER && !defined END
    // a blizzard: the air fills with snow a few blocks out and the sky turns white-grey
    float blizzard = blizzardAmount();
    if (isEyeInWater == 0 && blizzard > 0.001) {
        float fogDist = depth0 < 0.56 ? 0.0 : (depth0 >= 1.0 && !farLand ? 1e5 : dist);
        color = blizzardFog(color, fogDist, blizzard);
    }
#else
    float blizzard = 0.0;
#endif
#if defined SNOW_PARTICLES && !defined NETHER && !defined END
    // drifting snowflakes, in front of and behind what's nearby (the sky counts as infinitely far)
    if (isEyeInWater == 0) {
        float sceneDist = depth0 < 0.56 ? 0.0 : (depth0 >= 1.0 && !farLand ? 1e6 : dist);
        color = drawSnow(color, normalize(mat3(gbufferModelViewInverse) * viewDir), sceneDist, snowAmount(), blizzard);
    }
#endif
    if (any(isnan(color)) || any(isinf(color))) color = vec3(0.0);
    color = max(color, 0.0);
    // limit very bright pixels (sun sparkles etc.) so the bloom can't turn them into squares
    float lum = luminance(color);
    if (lum > 12.0) color *= 12.0 / lum;
#ifdef LIGHT_PILLARS
    outColor = vec4(color, pillarSrc);
#else
    outColor = vec4(color, 1.0);
#endif
}

#endif
