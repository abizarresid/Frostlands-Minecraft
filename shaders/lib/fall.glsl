// The shape of a falling sheet, shared by composite (how it looks) and composite5 (the mist at its foot).
// Needs: uniforms.glsl, common.glsl, lighting.glsl (indoorLight); colortex1, depthtex0.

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
