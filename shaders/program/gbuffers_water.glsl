// Translucent blocks: water, stained glass, ice, slime...
// Water itself is drawn almost invisibly here; composite.glsl does the real work
// (refraction, depth colour, reflections, sun glint) using the data written to colortex1.
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/swell.glsl"
// Realistic Waves (from the Boats N Waves mod, MIT licence, see lib/LICENSE_realwaves.txt): the same waves the boats ride.
// The mod hands its sea state to Iris as rw_* uniforms; without the mod rw_params0.x is 0 and Hearth's own swell is used.
#ifdef VERTEX
#define RW_SAMPLE_FIELD
#endif
#if !defined BOAT_WAKES
#define RW_FAR_ONLY      // leaves out the mod's drawn boat wakes (they looked fake here and cost a texture unit)
#endif
#include "/lib/realwaves.glsl"

#ifdef VERTEX

in vec4 mc_Entity;

out vec2 texcoord;
out vec2 lmcoord;
out vec4 glcolor;
out vec3 playerPos;
out vec3 viewNormal;
flat out int blockId;
out vec3 rwRest;             // the water surface point before the waves move it
#if WAVE_QUALITY == 1
out vec4 rwV0, rwV1, rwV3;   // local wave parameters for the fragment stage (rw_pack; Full quality only, v1.8.5)
#endif
out vec4 rwV2;               // Full: wave parameters; Fast: x marks "the mod's waves are here"
out vec3 rwNormal;           // Fast quality: the wave normal worked out at this block corner
out float rwFoam;            // Fast quality: foam at this block corner
out vec4 wfSig;              // what this corner tells us about falling water, from its height in the block (see below)

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    lmcoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    lmcoord = clamp(lmcoord * 33.05 / 32.0 - 1.05 / 32.0, 0.0, 1.0);
    glcolor = gl_Color;
    blockId = int(mc_Entity.x + 0.5);

    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    playerPos = (gbufferModelViewInverse * viewPos).xyz;

    rwRest = playerPos;
#if WAVE_QUALITY == 1
    rwV0 = vec4(0.0); rwV1 = vec4(0.0); rwV3 = vec4(0.0);
#endif
    rwV2 = vec4(0.0);

    // Falling water, read from where this corner sits in its block (before any waves move it). Minecraft puts the top
    // corners of still water at 0.888 of the block, of flowing water lower, and lifts a corner to the full block
    // (0.999) when the water beside it has more water on top: a column falling past, or the foot of a step. Side faces
    // run from the block floor (0) to those same heights, and to the full block on a falling column.
    //  x: top faces: 1 at a corner lifted by a falling column beside it (where a fall lands), 0 elsewhere
    //  y: side faces: 1 at a top corner below the full block (the lip the water pours over, or still water's edge),
    //     0 at the floor and all along a full-height falling column
    //  z: y times that corner's height, so z / y in the fragment is the height of the face's top edge
    //  w: top faces: 1 at a corner that isn't at still-water height (moving water); side faces: 1
    wfSig = vec4(0.0);
    if (blockId == ID_WATER) {
        float fy = fract(playerPos.y + cameraPosition.y);
        if (gl_Normal.y > 0.5) {
            wfSig.x = (fy > 0.95 || fy < 0.01) ? 1.0 : 0.0;
            wfSig.w = abs(fy - 0.8879) > 0.002 ? 1.0 : 0.0;
        } else if (gl_Normal.y > -0.5) {
            wfSig.y = (fy > 0.02 && fy < 0.95) ? 1.0 : 0.0;
            wfSig.z = wfSig.y * fy;
            wfSig.w = 1.0;
        }
    #ifdef WATER_STREAMS
        // Flowing Streams, the shape itself: a step in a stream is a ramp, a short straight drop and the landing, meeting
        // at hard creases. Corners where the water runs thin (the lip just before a drop) are pulled down toward the
        // floor, so the drop all but closes and the stream bends over the step in a gentle-steep-gentle S instead.
        // Only by height in the block, so every face sharing a corner moves it the same way (no cracks); still water
        // (0.888), full corners and the block floor don't move.
        // v1.8.5: gentler, and never closer than 0.07 to the block floor. The old pull (0.85 * fy below 0.65) left thin
        // water 0.017 above the ground (it flickered through) and folded mixed-height blocks into steep shards.
        bool moving = gl_Normal.y > 0.5 ? (wfSig.w > 0.5 && wfSig.x < 0.5) : (wfSig.y > 0.5);
        if (moving) {
            float drop = smoothstep(0.86, 0.25, fy) * 0.28 * fy;
            playerPos.y -= fy - max(fy - drop, min(fy, 0.07));
            viewPos = gbufferModelView * vec4(playerPos, 1.0);
            rwRest = playerPos;
        }
    #endif
    }
    rwNormal = vec3(0.0, 1.0, 0.0); rwFoam = 0.0;
#ifdef REAL_WAVES
    if (blockId == ID_WATER && rw_active()) {
    #if WAVE_QUALITY == 0
        // Fast: work the waves out once per block corner (a few hundred thousand corners instead of
        // millions of pixels) and let the fragment stage blend between them
        // Only within WAVE_RANGE: past it the sea fades to calm, so far-off ocean costs nothing
        vec3 sp = playerPos;
        float d = length(sp.xz);
        if (d < WAVE_RANGE && rw_is_surface_vertex(sp)) {
            float level = floor(sp.y + cameraPosition.y);
            RwLocal rwl;
            if (rw_local_at(sp, level, rwl)) {
                RwSurface rws = rw_eval(sp.xz, rwl, 0.0, false);
                // over shallow water a trough can't go below the sea floor: it used to dip under the sand,
                // so patches of sand and seagrass flicked in and out of the water as waves passed
                rws.offset.y = max(rws.offset.y, -rw_max_down(rwl));
                rws.offset.xz *= rw_side_damp(rwl);
                float fade = smoothstep(WAVE_RANGE, WAVE_RANGE * 0.7, d);
            #if OLD_HALLS > 0 && !defined NETHER && !defined END
                float hallV = hallAmount();
                if (hallV > 0.0) fade *= mix(1.0, 0.30, hallV);
            #endif
                playerPos = sp + rws.offset * fade;
                viewPos = gbufferModelView * vec4(playerPos, 1.0);
                rwNormal = normalize(mix(vec3(0.0, 1.0, 0.0), rws.normal, fade));
                float foamR = min(WAVE_RANGE, 56.0);   // whitecaps worked out within 56 blocks (they fade out before that anyway)
                rwFoam = (WAVE_FOAM > 0.0 && d < foamR) ? rw_foam(sp.xz, rwl, rws) * WAVE_FOAM * smoothstep(foamR, foamR * 0.7, d) : 0.0;
                if (!(rwFoam >= 0.0 && rwFoam < 100.0)) rwFoam = 0.0;   // NaN-proof
                rwV2.x = 1.0;   // marks "the mod's waves are here"
                rwV2.y = rw_wide_depth;   // (where rw_pack puts the depth; smoother, for the look of the shallows)
            }
        }
    #else
        // Full: pass the local wave parameters on, and work out every detail per pixel
        vec3 sp = playerPos;
        RwLocal rwl;
        if (rw_displace(sp, rwl)) {
            playerPos = sp;
            viewPos = gbufferModelView * vec4(playerPos, 1.0);
            rw_pack(rwl, rwV0, rwV1, rwV2, rwV3);
        }
    #endif
    }
#endif
#ifdef WATER_SWELL_ON
    // Hearth's own swell, only when the wave mod isn't running: roll the top of the water, only downward
    if (blockId == ID_WATER && gl_Normal.y > 0.5 && !rw_active()) {
        vec3 wp = playerPos + cameraPosition;
        vec2 g;
        float h = swellWave(wp.xz, frameTimeCounter, g);
        playerPos.y -= swellAmount(wp.y) * h;
        viewPos = gbufferModelView * vec4(playerPos, 1.0);
    }
#endif
    vec3 vn = gl_NormalMatrix * gl_Normal;
    viewNormal = dot(vn, vn) > 1e-8 ? normalize(vn) : vec3(0.0, 1.0, 0.0);

    gl_Position = gl_ProjectionMatrix * viewPos;
}

#endif

#ifdef FRAGMENT

uniform sampler2D gtexture;

in vec2 texcoord;
in vec2 lmcoord;
in vec4 glcolor;
in vec3 playerPos;
in vec3 viewNormal;
flat in int blockId;
in vec3 rwRest;
#if WAVE_QUALITY == 1
in vec4 rwV0, rwV1, rwV3;
#endif
in vec4 rwV2;
in vec3 rwNormal;
in float rwFoam;
in vec4 wfSig;

#include "/lib/sky.glsl"
#include "/lib/shadows.glsl"
#include "/lib/lighting.glsl"
#include "/lib/water.glsl"
#ifdef ICE_SHINE
#include "/lib/winter.glsl"
#endif

// Waterfalls: white water streaming down the face. gN is the face's real (unmoved) normal, wp its world position.
// Streaks run down the fall (or down the slope where water spills over a lip) and move with the water.
float waterfallFoam(vec3 wp, vec3 gN, float dist) {
    vec2 h = gN.xz;
    float hl = length(h);
    vec2 across = hl > 1e-3 ? vec2(-h.y, h.x) / hl : vec2(1.0, 0.0);
    float u = dot(wp.xz, across);
    float tm = mod(frameTimeCounter, 3600.0);
    float v = wp.y + tm * WATERFALL_SPEED;                       // features move down as time goes on
    float big = valueNoise(vec2(u * 2.2, v * 0.40));               // long ropes of white water
    float fine = valueNoise(vec2(u * 6.0 + 17.0, v * 0.9 + tm * 2.5));
    float near = smoothstep(96.0, 32.0, dist);                     // the fine streaks shimmer far away: fade them
    float streak = mix(big, big * 0.6 + fine * 0.4, near);
    return 0.35 + 0.65 * smoothstep(0.30, 0.80, streak);
}

// Value noise and its gradient from the same four hashes (the gradient costs a few multiplies, not more noise).
// x: value (equal to valueNoise(p)), yz: d/dp.
vec3 valueNoiseD(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    vec2 du = 6.0 * f * (1.0 - f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    float k1 = b - a, k2 = c - a, k4 = a - b - c + d;
    return vec3(a + k1 * u.x + k2 * u.y + k4 * u.x * u.y, du * vec2(k1 + k4 * u.y, k2 + k4 * u.x));
}

#ifdef WATERFALL_SHEET
// Waterfall Sheet: the fall drawn as one sheet of water running down the face, in place of Minecraft's texture (which
// repeats block by block, so a fall read as a stack of blocks). F: the way the water runs (straight down a fall, down the
// slope where it spills over a lip). The pattern lives in 2D: u across the flow (x + z, which runs on unbroken round
// the corners of a falling column) and v along it, scrolling with time.
// v1.8.5 r2 (Sid: "still looks really cheap", a scrolling blue strip): the ropes were blobs (stretched only 4:1, then
// warped), all moving at one speed. Real falling water is long thin strands, the fine ones falling faster than the broad
// body. Now: broad ropes stretched ~26:1 at the fall's speed, and thin strands (ridged noise: bright lines along the
// middle of each noise ridge) ~1/8 block wide and ~5 long, falling 1.6x faster, snaking a little. Still 3 value noises.
// How much of this turns white is decided in composite, which can see how far the water has fallen (it's glassy over
// the lip and whiter the further it drops) and where its edges are; this writes the raw strand field for that.
// x: white water at a typical point of the fall (fallback for where composite can't see the sheet), y: slope across the
// flow, z: slope along it, w: the strand field (0..1, white where high)
vec4 waterfallSheet(vec3 wp, vec3 F, float dist) {
    float tm = mod(frameTimeCounter, 3600.0);
    float along = dot(wp, F);
    float u = dot(wp - F * along, vec3(1.0, 0.0, 1.0));
#ifdef HAS_FALL_DETAIL
    const float LONG = 0.070, FINE = 0.12;                          // longer streaks
#else
    const float LONG = 0.10, FINE = 0.20;
#endif
    float v1 = along - tm * WATERFALL_SPEED;                        // the body of the fall
    float v2 = along - tm * WATERFALL_SPEED * 1.6;                  // thin strands, falling faster
    float near = smoothstep(96.0, 28.0, dist);                      // the thin strands shimmer far away: fade them
    float warp = (valueNoise(vec2(u * 0.7, v1 * 0.09)) - 0.5) * 0.5;
    vec3 big = valueNoiseD(vec2((u + warp) * 2.6, v1 * LONG));      // broad ropes ~0.4 block across, ~10 long
    float strand = 0.5;
    if (near > 0.0) {
        float fn = valueNoise(vec2((u + warp * 0.6) * 8.0 + 13.7, v2 * FINE));
        strand = 1.0 - abs(fn * 2.0 - 1.0);                         // ridges: thin bright lines
        strand = mix(0.5, strand * strand * 1.25, near);
    }
    float field = clamp(big.x * 0.62 + strand * 0.42 - 0.02, 0.0, 1.0);
#ifdef HAS_FALL_DETAIL
    // the water comes down in clumps: thick bright ribbons with darker water between, not even pinstripes
    float clump = valueNoise(vec2((u + warp) * 0.95 + 5.3, v1 * 0.24));
    field = clamp(field + (clump - 0.52) * 0.42 * near, 0.0, 1.0);
#endif
    float white = smoothstep(0.38, 0.62, field);
    vec2 slope = big.yz * vec2(2.6, 0.10) * 0.35 * smoothstep(64.0, 16.0, dist);
    return vec4(white, slope, field);
}
#endif

// Waterfall Splash: churned white water where a fall (or a step in a stream) lands. imp is 1 right at the falling
// column and 0 a block away (from the lifted corners, wfSig.x). Big soft patches drift and break up away from the column;
// close up, fine flecks of spray fizz on the water.
float waterfallSplash(vec3 wp, float imp, float tm, float dist) {
    float a = valueNoise(wp.xz * 2.6 + vec2(tm * 0.9, -tm * 0.6));
    float b = valueNoise(wp.xz * 5.5 - vec2(tm * 1.7, tm * 1.3));
    float churn = a * 0.6 + b * 0.4;
    // solid white right at the column, breaking up into patches about half a block out (r2: further out, and more of it)
    float f = smoothstep(0.22, 0.70, imp * (0.55 + 1.1 * churn));
    // and a lace of bubbles drifting further out, fading to nothing a block away (hides the block-shaped edge)
    float lace = smoothstep(0.55, 0.85, valueNoise(wp.xz * 4.3 + vec2(-tm * 0.5, tm * 0.8)) * 0.6 + churn * 0.5);
    f = max(f, lace * smoothstep(0.0, 0.5, imp) * 0.70);
    if (dist < 24.0) {
        // fine froth (v1.8.5: was 1/12-block white squares strobing at 12 Hz, which read as glitter)
        float froth = smoothstep(0.62, 0.88, valueNoise(wp.xz * 8.5 + vec2(tm * 2.2, -tm * 1.8)));
        f += froth * 0.3 * smoothstep(0.3, 0.9, imp) * smoothstep(24.0, 10.0, dist);
    }
    return clamp(f * WATERFALL_SPLASH, 0.0, 1.0);
}

#ifdef WATER_STREAMS
// Flowing Streams: moving water seen from above, drawn as one current. Minecraft builds flowing water from flat triangles
// with a height at each block corner, so lit by its own normals it reads as faceted glass. Here the normal comes from
// the way the water runs instead: a gentle lean downstream, long streaks that run with the current, a faster choppy layer
// where it's turbulent, and standing chevrons (riffles) where it tumbles over steps.
// D: the way the water runs (world xz, unit), turb: 0 (gentle) .. 1 (just below a step, steep). Returns the world normal
// (xyz) and white water (w).
// v1.8.5 (Sid: "faceted shards", "sparking out in a flat form"): the pattern was laid out along D, the way the water
// runs, which Minecraft sets block by block, and in raw world coordinates (dot(wp.xz, D) is ~1500 here): where the
// current turned from one block to the next the whole pattern jumped, so every bend shattered into shards. Now the noise
// lives in plain world xz and is carried along D (two layers half a cycle apart, crossfaded, the usual flow-map trick),
// so a turn only shifts it by about a block; and the normal tilts are 2-3x stronger, so it reads as rough moving water
// rather than smooth glass. Cost: 4 valueNoiseD near (2 far), was 5-6 valueNoise.
vec4 streamWater(vec3 wp, vec2 D, float turb, float dist) {
    float tm = mod(frameTimeCounter, 3600.0);
    float cyc = tm * 1.2;
    float ph0 = fract(cyc), ph1 = fract(cyc + 0.5);
    float w = abs(2.0 * ph0 - 1.0);                                 // layer 1's weight: 0 when it jumps back
    float flowAmt = WATERFALL_SPEED * 0.26;                          // noise cells per cycle (~1.5 blocks/s at speed 7)
    vec2 base = wp.xz * 1.4;
    vec2 o0 = D * (ph0 * flowAmt), o1 = D * (ph1 * flowAmt) + vec2(7.3, 3.1);
    float near = smoothstep(80.0, 24.0, dist);                      // fine detail would shimmer far off
    vec3 big = mix(valueNoiseD(base - o0), valueNoiseD(base - o1), w);
    vec3 fine = vec3(0.5, 0.0, 0.0);
    if (near > 0.0) fine = mix(valueNoiseD(base * 2.3 - o0 * 2.3 + 3.1), valueNoiseD(base * 2.3 - o1 * 2.3 + 3.1), w);
    vec3 nW = vec3(D.x * 0.06, 1.0, D.y * 0.06);                    // a gentle lean downstream
    // height field: big swells plus a finer chop, rougher where it tumbles and in rain
    vec2 grad = (big.yz + fine.yz * 2.3 * 0.45 * near) * 1.4;
    float amp = (0.12 + 0.14 * turb) * (1.0 + rainStrength * 0.5);
    nW.xz -= grad * amp;
    // white water: a few flecks riding a gentle current, breaking into rapids where it's rough
    float f = mix(big.x, big.x * 0.55 + fine.x * 0.45, near);
    float white = smoothstep(0.70 - 0.38 * turb, 0.93 - 0.26 * turb, f) * (0.25 + 0.75 * turb) * WATERFALL_FOAM;
    return vec4(normalize(nW), white);
}
#endif

/* RENDERTARGETS: 0,1,2 */
layout(location = 0) out vec4 outColor;
layout(location = 1) out vec4 outData;
layout(location = 2) out vec4 outFoam;   // r: whitecaps, surf and white water, g: falling sheets: the strand field;
                                         // surfaces: how close a fall lands (r2: was "seen from below", which nothing read),
                                         // a: moving water (falls, streams, where a fall lands) for composite's Water Joins

void main() {
    vec3 n = gl_FrontFacing ? viewNormal : -viewNormal;
    outFoam = vec4(0.0);
    // size of this pixel on the water, so the finest ripples don't shimmer (worked out before any branching)
    rw_footprint = max(length(dFdx(rwRest.xz)), length(dFdy(rwRest.xz)));
    // the face's real slope, from where its corners sit before any waves move them (also worked out before branching).
    // Vanilla gives the sloped tops of spilling water a flat "up" normal, so they used to be drawn as flat lake surface:
    // tilted mirror panels (the trapezoids) at the lip and the foot of every waterfall
    vec3 gN = cross(dFdx(rwRest), dFdy(rwRest));
    gN = dot(gN, gN) > 1e-14 ? normalize(gN) : vec3(0.0, 1.0, 0.0);

    if (blockId == ID_WATER) {
        // (v1.8.5: these derivatives moved inside the water branch, so glass and ice don't pay for them; blockId is flat
        //  per triangle, so a pixel quad never straddles the branch)
        // which way leads toward the falling column on the water around it: the slope of wfSig.x across the surface,
        // from its screen-space change and the surface's own
        vec2 dI = vec2(dFdx(wfSig.x), dFdy(wfSig.x));
        vec2 dPx = dFdx(rwRest.xz), dPy = dFdy(rwRest.xz);
        float det = dPx.x * dPy.y - dPx.y * dPy.x;
        vec2 impGrad = abs(det) > 1e-12 ? vec2(dPy.y * dI.x - dPx.y * dI.y, dPx.x * dI.y - dPy.x * dI.x) / det : vec2(0.0);
    #ifdef WATER_STREAMS
        // which way the water runs, read from Minecraft's own flowing texture: it turns the texture on each block so that
        // its v axis points along the flow (Sodium does the same). Unlike the slope of each triangle this is the same over
        // the whole block and steady from block to block, so the streaks don't break along the folds.
        vec2 dUx = dFdx(texcoord), dUy = dFdy(texcoord);
        vec2 flowV = abs(det) > 1e-12 ? vec2(dPy.y * dUx.y - dPx.y * dUy.y, dPx.x * dUy.y - dPy.x * dUx.y) / det : vec2(0.0);
    #endif
        vec3 wn = mat3(gbufferModelViewInverse) * n;
        // a top face that really slopes (water pouring over an edge, or spreading at the foot of a fall)
        // is drawn as falling water, not as lake surface; gently sloped river currents stay surface
        bool steep = abs(wn.y) > 0.5 && abs(gN.y) < 0.94;
    #ifdef WATER_STREAMS
        // Flowing Streams: spills are part of the stream, drawn by composite like the rest of its surface. Drawn as
        // sheets beside the surface triangles of the same block, every block split into a glassy and a milky triangle.
        bool sloped = false;
    #else
        bool sloped = steep;
    #endif
        bool isTop = abs(wn.y) > 0.5 && !sloped;
        if (sloped) {
            vec3 sn = mat3(gbufferModelView) * gN;
            n = dot(sn, mat3(gbufferModelView) * playerPos) > 0.0 ? -sn : sn;   // face the camera
        }

    #ifdef REAL_WAVES
        bool rwHere = isTop && rw_active() && rwV2.x > 1e-3;
    #else
        bool rwHere = false;
    #endif
    #ifdef REAL_WAVES
        if (rwHere) {
        #if WAVE_QUALITY == 0
            // Fast: the big waves come blended from the block corners; Hearth's cheap ripples add the fine detail
            vec3 waveN = normalize(rwNormal);
            vec3 rip = getWaterNormal(playerPos.xz + cameraPosition.xz, length(playerPos));
            float wy = max(waveN.y, 0.25), ry = max(rip.y, 0.25);   // steep crests: no divide-by-almost-zero
            waveN = normalize(vec3(waveN.x / wy + 0.6 * rip.x / ry, 1.0, waveN.z / wy + 0.6 * rip.z / ry));
            if (wn.y < 0.0) waveN.y = -waveN.y;
            n = mat3(gbufferModelView) * waveN;
            outFoam = vec4(clamp(rwFoam, 0.0, 1.0), 0.0, 0.0, 1.0);
        #else
            // the mod's waves: the same shape the boats ride, plus whitecaps and surf
            RwLocal rwl = rw_unpack(rwV0, rwV1, rwV2, rwV3);
            // full detail (ripples, slicks, micro waves) only close by; further out just the real waves,
            // which is much cheaper in storms when every wave layer is active
            float rwDist = length(rwRest);
            RwSurface rws = rw_eval(rwRest.xz, rwl, 0.0, rwDist < WAVE_DETAIL_DIST);
            vec3 waveN = normalize(rws.normal);
        #if OLD_HALLS > 0 && !defined NETHER && !defined END
            float hallW = hallAmount();
            if (hallW > 0.0) waveN = normalize(mix(waveN, vec3(0.0, 1.0, 0.0), hallW * 0.65));
        #endif
            if (wn.y < 0.0) waveN.y = -waveN.y;
            n = mat3(gbufferModelView) * waveN;
            float foam = (WAVE_FOAM > 0.0 && rwDist < 160.0) ? rw_foam(rwRest.xz, rwl, rws) * WAVE_FOAM * smoothstep(160.0, 120.0, rwDist) : 0.0;
            outFoam = vec4(clamp(foam, 0.0, 1.0), 0.0, 0.0, 1.0);
        #endif
        }
    #endif
    #ifdef WATER_STREAMS
        // how much of a top face is drawn as a running stream: from its corners only (moving water, and where a fall
        // lands), which every triangle and every block shares, so it runs on smoothly. v1.8.5: it came from each
        // triangle's own slope, so one block's two triangles could be lake and stream: faceted shards at every corner.
        float streamPre = (isTop && !rwHere) ? clamp(smoothstep(0.0, 0.35, wfSig.w) + clamp(wfSig.x, 0.0, 1.0) * 1.2, 0.0, 1.0) : 0.0;
        bool lakeRipples = !(streamPre >= 0.999 && wfSig.x <= 0.0);   // fully stream: the lake ripples would be replaced
    #else
        bool lakeRipples = true;
    #endif
    #ifdef WATER_WAVES
        if (isTop && !rwHere && lakeRipples) {
            vec3 waveN = getWaterNormal(playerPos.xz + cameraPosition.xz, length(playerPos));
        #ifdef WATER_SWELL_ON
            // tilt the surface with the swell as well as the small ripples
            vec3 wpS = playerPos + cameraPosition;
            vec2 gS;
            swellWave(wpS.xz, frameTimeCounter, gS);
            float aS = rw_active() ? 0.0 : swellAmount(wpS.y);
            waveN = normalize(vec3(waveN.x / waveN.y + aS * gS.x, 1.0, waveN.z / waveN.y + aS * gS.y));
        #endif
            if (wn.y < 0.0) waveN.y = -waveN.y;
            n = mat3(gbufferModelView) * waveN;
        }
    #endif

        float dist = length(playerPos);
        vec3 wpS = rwRest + cameraPosition;
        float tmS = mod(frameTimeCounter, 3600.0);
        // where a fall or a step lands: churned white water (Waterfall Splash)
        float imp = clamp(wfSig.x, 0.0, 1.0);
        float splash = (WATERFALL_SPLASH > 0.0 && imp > 0.003) ? waterfallSplash(wpS, imp, tmS, dist) : 0.0;
        // moving water, for composite's Water Joins: still lakes and the sea are left alone
        float flowFlag = (wfSig.w > 0.001 || imp > 0.003) ? 1.0 : 0.0;
        float streamW = 0.0;   // how much of a top face is drawn as a running stream (composite makes it less glassy)
    #ifdef WATER_STREAMS
        float fl = length(flowV);
        vec2 D = fl > 1e-6 ? flowV / fl : (length(gN.xz) > 1e-3 ? normalize(gN.xz) : vec2(0.0, 1.0));
    #endif
        // (v1.8.5: the short drop at a step in a stream is a falling sheet again, not drawn as part of the surface: as
        //  surface it got a streak pattern that ignored height (vertical barcode stripes), and Water Joins and the foot
        //  splash both skipped it, so every step was a pale glass band with hard top and bottom edges)
        bool topMask = isTop;
        // colortex2 g (nothing else reads it off the underside of the surface): on a falling sheet the strand field, for
        // composite to turn white by how far the water has fallen; on a surface where a fall lands, how close (for mist)
        float gOut = isTop ? imp : 0.0;
        float sheetTop = 1.0;   // falling sheets: how high up its block this face's top edge is (1 on a full falling column)

        if (isTop) {
            // invisible here; composite draws the surface
            outColor = vec4(0.0);
            if (splash > 0.0) {
                // rings of ripples running out from where the water lands
                float gl = length(impGrad);
                if (gl > 1e-4) {
                    vec2 outward = -impGrad / gl;
                    float ph = (1.0 - imp) * 10.0 - tmS * 7.0 + valueNoise(wpS.xz * 1.7) * 2.5;
                    float tilt = cos(ph) * 0.28 * imp * WATERFALL_SPLASH;
                    vec3 nW = mat3(gbufferModelViewInverse) * n;
                    nW = normalize(nW - vec3(outward.x, 0.0, outward.y) * tilt * sign(nW.y));
                    n = mat3(gbufferModelView) * nW;
                }
                outFoam.r = max(outFoam.r, splash);
            }
        #ifdef WATER_STREAMS
            // moving water: one running current in place of the faceted triangles (the lake ripples stay on still water)
            // how much of a stream it is (streamPre, above: moving water, or stirred where a fall lands)
            streamW = streamPre;
            if (streamW > 0.0) {
                // rough only where it lands below a step: imp runs smoothly over the surface (not triangle by triangle,
                // which lit the spills up as flat pale bands), wavered so the foam line isn't straight block to block
                // (v1.8.5: the wavering noise is only worked out where a fall lands; it was multiplied by 0 elsewhere)
                float impW = imp > 0.0 ? imp + (valueNoise(wpS.xz * 1.9 + vec2(tmS * 0.3, 0.0)) - 0.5) * 0.6 * smoothstep(0.0, 0.3, imp) : 0.0;
                float turb = clamp(impW * 1.2, 0.0, 1.0);
                vec4 st = streamWater(wpS, D, turb, dist);
                vec3 nW = mat3(gbufferModelViewInverse) * n;
                vec3 sN = st.xyz;
                if (nW.y < 0.0) sN.y = -sN.y;
                // keep the splash ripples (already in n) on top of the stream where a fall lands
                vec3 nS = normalize(sN + vec3(nW.x, 0.0, nW.z) * imp);
                n = mat3(gbufferModelView) * normalize(mix(nW, nS, streamW));
                outFoam.r = max(outFoam.r, st.w * streamW);
            }
        #else
            // rapids: where a surface tilts more than a river's gentle slope (just below a step), a little white water
            float rapids = smoothstep(0.99, 0.94, abs(gN.y));
            if (WATERFALL_FOAM > 0.0 && rapids > 0.0)
                outFoam.r = max(outFoam.r, waterfallFoam(wpS, gN, dist) * WATERFALL_FOAM * rapids * 0.7);
        #endif
        } else {
            // waterfalls, water spilling over a lip, and the sides of flowing water: a sheet of water with white water
            // streaming down it (composite lights the white water like snow, from outFoam.r)
            vec3 gNf = sloped ? gN : wn;
            if (dot(gNf, playerPos) > 0.0) gNf = -gNf;   // face the camera
            // the edge of a still lake or pond seen through glass or ice is not a waterfall: its top edge sits at
            // still-water height (falls and lips run to the full block or lower)
            float edgeW = clamp(wfSig.y, 0.0, 1.0);
            float edgeH = edgeW > 1e-3 ? wfSig.z / wfSig.y : 1.0;
            bool stillSide = !sloped && edgeW > 1e-3 && abs(edgeH - 0.8879) < 0.004;
            if (!sloped) sheetTop = clamp(edgeH, 0.0, 1.0);
            if (stillSide) flowFlag = 0.0;
            vec3 light = getAmbientColor() * lmcoord.y * lmcoord.y + getTorchLight(lmcoord.x) * 0.5;
        #if OLD_HALLS > 0 && !defined NETHER && !defined END
            {
                float hallF = hallAmount();
                if (hallF > 0.0) light *= mix(vec3(1.0), vec3(0.34, 0.38, 0.46), hallF);
            }
        #endif
            float white;
        #ifdef WATERFALL_SHEET
            vec3 F = vec3(0.0, -1.0, 0.0) + gNf * gNf.y;
            F = dot(F, F) > 1e-6 ? normalize(F) : vec3(0.0, -1.0, 0.0);
            vec3 A = normalize(cross(F, gNf));
            // (the edge of a still pond seen through glass is no fall: no ropes there, and no noise worked out)
            vec4 sh = stillSide ? vec4(0.0, 0.0, 0.0, 0.5) : waterfallSheet(wpS, F, dist);
            gOut = sh.w;
            vec3 nW = gNf;
            float clear = 0.0;   // the water is glassy where it first pours over the lip, and turns white as it falls
            if (sloped) {
                // spilling over an edge: flattens toward the water above at the high end, and steepens into the drop
                // at the low end, so it curves over the lip instead of folding at block edges
                float s = smoothstep(0.92, 0.40, fract(wpS.y));
                vec3 outH = normalize(vec3(gNf.x, 0.0, gNf.z));
                nW = normalize(gNf + vec3(0.0, 0.7 * (1.0 - s), 0.0) + outH * (0.7 * s));
                clear = (1.0 - s) * 0.3;
            } else if (edgeW > 1e-3 && !stillSide) {
                // the short face the water pours over: rounded over its top edge
                nW = normalize(gNf + vec3(0.0, 1.2 * edgeW * edgeW, 0.0));
            #ifdef WATER_STREAMS
                clear = edgeW * 0.2;   // a stream tumbling down a step is white almost all the way
            #else
                clear = edgeW * 0.5;
            #endif
            }
            // ropes of water: the sheet rises and falls across the flow and ripples along it (v1.8.5: was across only,
            // and a third as strong, so a fall shaded like fluted glass)
            nW = normalize(nW + A * (sh.y * 0.30) - F * (sh.z * 0.15));
            white = stillSide ? 0.0 : sh.x * WATERFALL_FOAM * (1.0 - clear) * (sloped ? 1.2 : 1.0);   // spills are churned
        #ifdef WATER_STREAMS
            // a short drop (a step in a stream, under a block high): churned white water
            if (edgeW > 1e-3 && !stillSide) white = max(white, (0.45 + 0.55 * sh.x) * WATERFALL_FOAM * (1.0 - clear));
        #endif
            white = max(white, splash);
            float wc = clamp(white, 0.0, 1.0);
            vec3 L = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
            light += getDirectLightColor() * (0.08 + 0.22 * max(dot(nW, L), 0.0)) * lmcoord.y * lmcoord.y;
            float detail = 0.80 + 0.35 * (sh.w - 0.5);
            // composite draws the sheet (body, reflection, white water lit like snow, in shadow where the shadow map
            // says so). Only a faint fallback colour goes in here, for where composite can't see the water: behind glass
            // or ice (they overwrite the water's data) and from under water. v1.8.5: it was 38-70% opaque milky blue,
            // which composite then took as the background and shaded again (the pale glass-pillar look).
            // (r2: fainter still when your eyes are out of the water, where composite does draw the sheet: this milky
            //  layer is part of what composite sees behind the sheet, and made every fall and step a pale glass pane)
            float fbA = isEyeInWater == 1 ? 0.14 + 0.24 * wc : 0.05 + 0.10 * wc;
            outColor = vec4(mix(vec3(0.20, 0.42, 0.45), vec3(0.55, 0.68, 0.70), wc) * detail * light * 1.5,
                            stillSide ? 0.22 : fbA);
            n = mat3(gbufferModelView) * nW;
        #else
            // (v1.8.3) Minecraft's own texture, block by block
            vec4 tex = texture(gtexture, texcoord);
            float detail = luminance(tex.rgb);
            light += getDirectLightColor() * 0.15;
            white = (WATERFALL_FOAM > 0.0 && !stillSide) ? waterfallFoam(wpS, gNf, dist) * WATERFALL_FOAM : 0.0;
            white = max(white, splash);
            float wc = clamp(white, 0.0, 1.0);
            outColor = vec4(mix(vec3(0.20, 0.42, 0.45), vec3(0.55, 0.68, 0.70), wc) * detail * light * 1.5, 0.30 + 0.25 * wc);
        #endif
            outFoam = vec4(clamp(white * 0.85, 0.0, 1.0), 0.0, 0.0, 1.0);
        }
        // a: > 0.5 means water top surface, 0.1..0.5 means water side
        float mask = topMask ? 0.6 + 0.4 * lmcoord.y : 0.15 + 0.3 * lmcoord.y;
        // b: block light; on a falling sheet (r2) with the height of its top edge in its block packed below it: the
        // integer part (of b * 256) is block light in 255ths, the fraction 0.02 + 0.94 * height. (RGBA16: room to spare.)
        float bOut = topMask ? lmcoord.x : (floor(lmcoord.x * 255.0 + 0.5) + 0.02 + 0.94 * sheetTop) / 256.0;
        outData = vec4(encodeNormal(n), bOut, mask);
        // remember when we're looking at the surface from underneath (under a wave, or swimming)
        // only a real "from below" when the surface is above your eyes: tilted wave faces seen at a grazing angle
        // from above can also face away from the camera, and used to paint dark boxes over swimmers
        bool belowSurface = isTop && !gl_FrontFacing && playerPos.y > -0.05;
        // a: still water 0 .. 0.49, how deep the sea is here (8 blocks and more = 0.49; 0 = not known);
        // moving water 0.51 .. 1, rising with how much it's drawn as a running stream
        float bedDepth = rwHere ? 0.49 * clamp(rwV2.y / 8.0, 0.0, 1.0) : 0.0;
        outFoam = vec4(outFoam.r, belowSurface ? 0.0 : clamp(gOut, 0.0, 1.0), 0.0, flowFlag > 0.0 ? 0.51 + 0.49 * clamp(streamW, 0.0, 1.0) : bedDepth);
    } else {
        vec4 albedo = texture(gtexture, texcoord) * glcolor;
        if (albedo.a < 0.02) discard;
        if (dot(mat3(gbufferModelViewInverse) * viewNormal, playerPos) > 0.0) discard;   // only the side facing you: with Distant Horizons back faces are drawn too, and a pane flickers against its sill
        albedo.rgb = toLinear(albedo.rgb);
        vec3 wn = mat3(gbufferModelViewInverse) * n;
        vec3 lit = computeLighting(albedo.rgb, playerPos, wn, n, lmcoord, blockId, true);
    #ifdef ICE_SHINE
        if (blockId == ID_ICE) {
            // see-through ice: glassy and frosty, and more solid-looking where it reflects (glancing angles)
            float iceFresnel;
            lit = iceShine(lit, mat3(gbufferModelView) * playerPos, n, playerPos + cameraPosition, lmcoord, iceFresnel);
            albedo.a = mix(albedo.a, 1.0, iceFresnel * 0.55);
            // ice on the sea: whitened, or it is a window onto the bed that the water beside it hides
            if (wn.y > 0.5 && abs(playerPos.y + cameraPosition.y - 63.0) < 0.2) albedo.a = max(albedo.a, 0.85 * smoothstep(0.1, 0.5, lmcoord.y));
        }
    #endif
        outColor = vec4(lit, albedo.a);
        outData = vec4(0.0);
    }
}

#endif
