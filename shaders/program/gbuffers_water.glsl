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
out vec4 rwV0, rwV1, rwV2, rwV3;   // local wave parameters for the fragment stage (rw_pack)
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
    rwV0 = vec4(0.0); rwV1 = vec4(0.0); rwV2 = vec4(0.0); rwV3 = vec4(0.0);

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
        // Flowing Streams, the shape itself. Minecraft builds a stream running down steps as a flat-ish stretch on every
        // block, a short ramp and a straight drop onto the next, so it reads as stairs. Its corner heights follow a
        // pattern, though: thin corners (~0.3 of the block) at each lip, middling ones (~0.7) half way along, and full
        // ones (1.0) where the water lands below a drop. Remapping every moving corner's height along a curve (thin ones
        // to the floor, middling ones down to about half) puts those corners on one even slope: the stairs become a
        // single incline of running water, the drop at each lip closes up. Only by height in the block, so every face
        // sharing a corner moves it the same way (no cracks); still water (0.888), landing corners (1.0) and the block
        // floor don't move, so pools, lakes and the foot of real waterfalls keep their shape. A thin film never sinks
        // below 0.04 (it would flicker against the ground under it).
        bool moving = gl_Normal.y > 0.5 ? (wfSig.w > 0.5 && wfSig.x < 0.5) : (wfSig.y > 0.5);
        if (moving && fy < 0.885) {
            float t = fy / 0.888;
            float h = max(mix(fy, 0.888 * t * t * t, 0.95), min(fy, 0.04));
            playerPos.y += h - fy;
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
                playerPos = sp + rws.offset * fade;
                viewPos = gbufferModelView * vec4(playerPos, 1.0);
                rwNormal = normalize(mix(vec3(0.0, 1.0, 0.0), rws.normal, fade));
                float foamR = min(WAVE_RANGE, 56.0);   // whitecaps worked out within 56 blocks (they fade out before that anyway)
                rwFoam = (WAVE_FOAM > 0.0 && d < foamR) ? rw_foam(sp.xz, rwl, rws) * WAVE_FOAM * smoothstep(foamR, foamR * 0.7, d) : 0.0;
                if (!(rwFoam >= 0.0 && rwFoam < 100.0)) rwFoam = 0.0;   // NaN-proof
                rwV2.x = 1.0;   // marks "the mod's waves are here"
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
in vec4 rwV0, rwV1, rwV2, rwV3;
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

#ifdef WATERFALL_SHEET
// Waterfall Sheet: the fall drawn as one sheet of water running down the face, in place of Minecraft's texture (which
// repeats block by block, so a fall read as a stack of blocks). The pattern is worked out from the world position in 3D
// with the part along the flow taken out, so it runs on unbroken across block seams and round the corners of a falling
// column. F: the way the water runs (straight down a fall, down the slope where it spills over a lip), A: across it.
// x: white water (0.35..1, like waterfallFoam), y: how steeply the ropes of water rise and fall across the flow (for the
// normal), z: fine detail for the sheet's colour.
vec3 waterfallSheet(vec3 wp, vec3 F, vec3 A, float dist) {
    float tm = mod(frameTimeCounter, 3600.0);
    float along = dot(wp, F) - tm * WATERFALL_SPEED;              // features run down the face as time goes on
    vec3 q = wp - F * dot(wp, F);
    vec3 p = q * 2.2 + F * along * 0.40;
    float big = valueNoise3D(p);                                   // long ropes of white water
    float near = smoothstep(96.0, 32.0, dist);                     // the fine streaks shimmer far away: fade them
    float ropes = 0.0, fine = 0.5;
    if (near > 0.0) {
        ropes = (valueNoise3D(p + A * 0.13) - big) / 0.13 * smoothstep(64.0, 16.0, dist);
        fine = valueNoise3D(q * 6.0 + F * (along * 0.9 - tm * 2.5) + 17.0);
    }
    float streak = mix(big, big * 0.6 + fine * 0.4, near);
    return vec3(0.35 + 0.65 * smoothstep(0.30, 0.80, streak), ropes, fine);
}
#endif

// Waterfall Splash: churned white water where a fall (or a step in a stream) lands. imp is 1 right at the falling
// column and 0 a block away (from the lifted corners, wfSig.x). Big soft patches drift and break up away from the column;
// close up, fine flecks of spray fizz on the water.
float waterfallSplash(vec3 wp, float imp, float tm, float dist) {
    float a = valueNoise(wp.xz * 2.6 + vec2(tm * 0.9, -tm * 0.6));
    float b = valueNoise(wp.xz * 5.5 - vec2(tm * 1.7, tm * 1.3));
    float churn = a * 0.6 + b * 0.4;
    // solid white right at the column, breaking up into patches about half a block out
    float f = smoothstep(0.30, 0.85, imp * (0.45 + 1.1 * churn));
    // and a lace of bubbles drifting further out, fading to nothing a block away (hides the block-shaped edge)
    float lace = smoothstep(0.55, 0.85, valueNoise(wp.xz * 4.3 + vec2(-tm * 0.5, tm * 0.8)) * 0.6 + churn * 0.5);
    f = max(f, lace * smoothstep(0.0, 0.6, imp) * 0.55);
    if (dist < 24.0) {
        float fizz = step(0.82, hash12(floor(wp.xz * 12.0) + floor(tm * 12.0) * vec2(7.13, 3.71)));
        f += fizz * 0.3 * smoothstep(0.3, 0.9, imp) * smoothstep(24.0, 12.0, dist);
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
vec4 streamWater(vec3 wp, vec2 D, float turb, float dist) {
    float tm = mod(frameTimeCounter, 3600.0);
    vec2 A = vec2(-D.y, D.x);
    float al = dot(wp.xz, D), ac = dot(wp.xz, A);
    float spd = WATERFALL_SPEED * 0.3;                              // a stream runs slower than a fall
    float near = smoothstep(80.0, 24.0, dist);                      // fine detail would shimmer far off
    vec2 p1 = vec2(ac * 3.2, (al - tm * spd) * 0.45);               // long streaks along the current
    float s1 = valueNoise(p1);
    vec2 p2 = vec2(ac * 6.0 + 9.1, (al - tm * spd * 1.8) * 1.3);    // choppy, faster, mostly where it's rough
    float s2 = valueNoise(p2);
    vec3 nW = vec3(D.x * 0.05, 1.0, D.y * 0.05);                    // a gentle lean downstream
    float white = 0.0;
    if (near > 0.0) {
        float gA = (valueNoise(p1 + vec2(0.3, 0.0)) - s1) / 0.3 * 0.75;    // the streaks rise and fall across the flow
        float gL = (valueNoise(p2 + vec2(0.0, 0.3)) - s2) / 0.3;    // the chop rises and falls along it
        // riffles: V-shaped standing waves, still on the water while it runs through them, strongest at steps
        float ph = al * 5.0 + abs(fract(ac * 0.55) - 0.5) * 7.0 + valueNoise(wp.xz * 0.9) * 2.5 + sin(tm * 1.3) * 0.3;
        float rif = sin(ph) * (0.03 + 0.08 * turb);
        vec2 tilt = A * (gA * 0.07) + D * (gL * 0.05 * (0.4 + turb) + rif);
        nW.xz += tilt * near;
    }
    // white water: a few flecks riding a gentle current, breaking into rapids where it's rough
    float f = s1 * 0.45 + s2 * 0.55;
    white = smoothstep(0.72 - 0.42 * turb, 0.95 - 0.30 * turb, f) * (0.30 + 0.70 * turb) * WATERFALL_FOAM;
    return vec4(normalize(nW), white);
}
#endif

/* RENDERTARGETS: 0,1,2 */
layout(location = 0) out vec4 outColor;
layout(location = 1) out vec4 outData;
layout(location = 2) out vec4 outFoam;   // r: whitecaps, surf and white water, g: 1 = water surface seen from below,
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
    // which way leads toward the falling column on the water around it (also before branching): the slope of wfSig.x
    // across the surface, from its screen-space change and the surface's own
    vec2 dI = vec2(dFdx(wfSig.x), dFdy(wfSig.x));
    vec2 dPx = dFdx(rwRest.xz), dPy = dFdy(rwRest.xz);
    float det = dPx.x * dPy.y - dPx.y * dPy.x;
    vec2 impGrad = abs(det) > 1e-12 ? vec2(dPy.y * dI.x - dPx.y * dI.y, dPx.x * dI.y - dPy.x * dI.x) / det : vec2(0.0);
#ifdef WATER_STREAMS
    float edgeFw = fwidth(wfSig.y);   // > 0 all over a short side face (a drop), 0 on a full-height falling column
    // which way the water runs, read from Minecraft's own flowing texture: it turns the texture on each block so that
    // its v axis points along the flow (Sodium does the same). Unlike the slope of each triangle this is the same over
    // the whole block and steady from block to block, so the streaks don't break along the folds.
    vec2 dUx = dFdx(texcoord), dUy = dFdy(texcoord);
    vec2 flowV = abs(det) > 1e-12 ? vec2(dPy.y * dUx.y - dPx.y * dUy.y, dPx.x * dUy.y - dPy.x * dUx.y) / det : vec2(0.0);
#endif

    if (blockId == ID_WATER) {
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
            if (wn.y < 0.0) waveN.y = -waveN.y;
            n = mat3(gbufferModelView) * waveN;
            float foam = (WAVE_FOAM > 0.0 && rwDist < 160.0) ? rw_foam(rwRest.xz, rwl, rws) * WAVE_FOAM * smoothstep(160.0, 120.0, rwDist) : 0.0;
            outFoam = vec4(clamp(foam, 0.0, 1.0), 0.0, 0.0, 1.0);
        #endif
        }
    #endif
    #ifdef WATER_WAVES
        if (isTop && !rwHere) {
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
        // the short side face where a stream drops down a step (its top edge below the full block, and not the edge of
        // still water seen through glass or ice, which sits at 0.888)
        bool dropFace = false;
        if (!isTop && abs(wn.y) < 0.5 && (wfSig.y > 1e-3 || edgeFw > 1e-5)) {
            float eh = wfSig.y > 1e-3 ? wfSig.z / wfSig.y : 0.0;
            dropFace = !(wfSig.y > 1e-3 && abs(eh - 0.8879) < 0.004);
        }
        bool topMask = isTop || dropFace;
    #else
        bool topMask = isTop;
    #endif

        if (isTop) {
            // invisible here; composite draws the surface
            outColor = vec4(0.0);
        #ifdef WATER_STREAMS
            // on a stream running down steps the water no longer drops at each step (see the vertex shader), so where
            // it meets the next block is no landing: keep the splash for water landing in a pool or a flat run
            splash *= 1.0 - 0.8 * smoothstep(0.25, 0.5, length(gN.xz) / max(abs(gN.y), 0.1));
        #endif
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
            // how much of a stream it is: water running down a slope, or stirred where it lands. Thin water spreading
            // nearly flat (over a lake or a basin) keeps the blue lake look, blending smoothly into the stream as it
            // steepens (composite evens the blend out across neighbouring triangles, with Water Joins on)
            float slope = length(gN.xz) / max(abs(gN.y), 0.1);
            streamW = rwHere ? 0.0 : smoothstep(0.0, 0.6, wfSig.w) * max(smoothstep(0.03, 0.24, slope), clamp(imp * 1.5, 0.0, 1.0));
            if (streamW > 0.0) {
                // rough only where it lands below a step: imp runs smoothly over the surface (not triangle by triangle,
                // which lit the spills up as flat pale bands), wavered so the foam line isn't straight block to block
                float impW = imp + (valueNoise(wpS.xz * 1.9 + vec2(tmS * 0.3, 0.0)) - 0.5) * 0.6 * smoothstep(0.0, 0.3, imp);
                // rough all along a steep run (the remapped corners make its slope even, so this no longer changes
                // block by block), churned more where water lands in a pool or a flat run
                float turb = clamp(max(impW * 0.75 * (1.0 - 0.6 * smoothstep(0.25, 0.5, slope)), smoothstep(0.2, 0.6, slope) * 0.75), 0.0, 1.0);
                vec4 st = streamWater(wpS, D, turb, dist);
                vec3 nW = mat3(gbufferModelViewInverse) * n;
                // the stream's own ripples on top of the slope it runs down: one even incline along the current
                // (not each triangle's own tilt, which showed the diagonal of every block as a crease)
                vec3 base = normalize(vec3(D.x * 0.45, 1.0, D.y * 0.45));
                vec3 sN = normalize(base / base.y + vec3(st.x, 0.0, st.z) / max(st.y, 0.1));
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
    #ifdef WATER_STREAMS
        } else if (dropFace) {
            // Flowing Streams: the short drop at a step, drawn by composite as part of the stream (it was a pale sheet
            // with hard edges top and bottom, so every step read as a box). Shaded as the stream bending over the step:
            // the normal is flat (like the water above and below) at both edges and leans downstream in between.
            outColor = vec4(0.0);
            float t = clamp(wfSig.y, 0.0, 1.0);                         // 0 at the foot of the drop, 1 at its top edge
            vec3 outN = mat3(gbufferModelViewInverse) * viewNormal;    // out of the water, the way it pours
            vec2 Dd = length(outN.xz) > 1e-3 ? normalize(outN.xz) : D;
            float lean = sin(3.14159 * t);
            vec3 nP = vec3(Dd.x * 1.3 * lean, 1.0, Dd.y * 1.3 * lean);
            // white water: none at the lip (like the water running into it), churning up toward the foot where it lands
            // (like the landing below), the line wavering across the step
            float edgeH = wfSig.y > 1e-3 ? wfSig.z / wfSig.y : 0.3;
            float rough = (1.0 - t) * 1.35 + (valueNoise(wpS.xz * 2.3 + vec2(0.0, tmS * 0.8)) - 0.5) * 0.7 - 0.15;
            float turb = clamp(rough, 0.0, 1.0) * smoothstep(0.03, 0.25, edgeH);
            vec4 st = streamWater(wpS, Dd, turb, dist);
            vec3 nW = normalize(nP + vec3(st.x, 0.0, st.z) / max(st.y, 0.1));
            n = mat3(gbufferModelView) * nW;
            outFoam.r = st.w;
            streamW = 1.0;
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
            if (stillSide) flowFlag = 0.0;
            vec3 light = getAmbientColor() * lmcoord.y * lmcoord.y + getTorchLight(lmcoord.x) * 0.5;
            float white;
        #ifdef WATERFALL_SHEET
            vec3 F = vec3(0.0, -1.0, 0.0) + gNf * gNf.y;
            F = dot(F, F) > 1e-6 ? normalize(F) : vec3(0.0, -1.0, 0.0);
            vec3 A = normalize(cross(F, gNf));
            vec3 sh = waterfallSheet(wpS, F, A, dist);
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
            nW = normalize(nW + A * (sh.y * 0.12));   // ropes of water
            white = stillSide ? 0.0 : sh.x * WATERFALL_FOAM * (1.0 - clear) * (sloped ? 1.2 : 1.0);   // spills are churned
        #ifdef WATER_STREAMS
            // a short drop (a step in a stream, under a block high): churned white water
            if (edgeW > 1e-3 && !stillSide) white = max(white, (0.45 + 0.55 * sh.x) * WATERFALL_FOAM * (1.0 - clear));
        #endif
            white = max(white, splash);
            float wc = clamp(white, 0.0, 1.0);
            vec3 L = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
            light += getDirectLightColor() * (0.08 + 0.22 * max(dot(nW, L), 0.0)) * lmcoord.y * lmcoord.y;
            float detail = 0.80 + 0.35 * (sh.z - 0.5);
            outColor = vec4(mix(vec3(0.20, 0.42, 0.45), vec3(0.55, 0.68, 0.70), wc) * detail * light * 1.5,
                            stillSide ? 0.30 : 0.38 + 0.32 * wc);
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
        outData = vec4(encodeNormal(n), lmcoord.x, mask);
        // remember when we're looking at the surface from underneath (under a wave, or swimming)
        // only a real "from below" when the surface is above your eyes: tilted wave faces seen at a grazing angle
        // from above can also face away from the camera, and used to paint dark boxes over swimmers
        bool belowSurface = isTop && !gl_FrontFacing && playerPos.y > -0.05;
        // a: 0 = still water; moving water 0.51 .. 1, rising with how much it's drawn as a running stream
        outFoam = vec4(outFoam.r, belowSurface ? 1.0 : 0.0, 0.0, flowFlag > 0.0 ? 0.51 + 0.49 * clamp(streamW, 0.0, 1.0) : 0.0);
    } else {
        vec4 albedo = texture(gtexture, texcoord) * glcolor;
        if (albedo.a < 0.02) discard;
        albedo.rgb = toLinear(albedo.rgb);
        vec3 wn = mat3(gbufferModelViewInverse) * n;
        vec3 lit = computeLighting(albedo.rgb, playerPos, wn, n, lmcoord, blockId, true);
    #ifdef ICE_SHINE
        if (blockId == ID_ICE) {
            // see-through ice: glassy and frosty, and more solid-looking where it reflects (glancing angles)
            float iceFresnel;
            lit = iceShine(lit, mat3(gbufferModelView) * playerPos, n, playerPos + cameraPosition, lmcoord, iceFresnel);
            albedo.a = mix(albedo.a, 1.0, iceFresnel * 0.55);
        }
    #endif
        outColor = vec4(lit, albedo.a);
        outData = vec4(0.0);
    }
}

#endif
