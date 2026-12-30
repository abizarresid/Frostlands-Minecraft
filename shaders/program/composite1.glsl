// God rays: light shafts streaming from the sun through gaps in trees and clouds.
// Light Rays: shafts of sun or moon light through windows and openings, marched through the shadow map (to colortex4;
// final.glsl softens them and adds them in).
/*
const int colortex4Format = RGBA16F;
const bool colortex4Clear = false;
*/
#include "/lib/settings.glsl"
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
uniform sampler2D depthtex0;

in vec2 texcoord;

uniform sampler2D colortex3;
uniform float frameTime;
#ifdef DISTANT_HORIZONS
uniform sampler2D dhDepthTex0;
#endif
#include "/lib/sky.glsl"
#if defined LIGHT_RAYS && defined SHADOWS && !defined NETHER && !defined END
    #define HAS_LIGHT_RAYS
#endif
#ifdef HAS_LIGHT_RAYS
#include "/lib/shadows.glsl"
#ifdef LIGHT_RAYS_GLASS
const bool shadowHardwareFiltering0 = true;   // shadowtex0 compared in hardware, like shadowtex1
uniform sampler2DShadow shadowtex0;   // with stained glass, ice and water (shadowtex1 has only opaque blocks)
uniform sampler2D shadowcolor0;       // their colour, from the shadow pass
#endif

// Light Rays. March from the eye toward this pixel (at most 40 blocks; 24 into the sky) and count how much of the way
// is in sun- or moonlight, from the shadow map: lit stretches beside shadowed ones are the shafts. The two ends are put
// in shadow space once and the samples are lerped between them (the shadow projection is orthographic), so a sample
// is a lerp, the distortion and one shadow tap (two and a colour fetch only where stained glass is in the way).
// The haze is thin outdoors and thicker when you're enclosed (your eye's sky light), so a dark hall fills with shafts
// while an open field doesn't fog over. Light through stained glass takes its colour.
// Cost per pixel: LIGHT_RAY_SAMPLES x (1 shadow tap, +1 tap and 1 colour fetch with glass in the way) + 2 mat4.
vec3 lightRays(vec3 viewPos, bool sky, float noise) {
    vec3 pp = mat3(gbufferModelViewInverse) * viewPos;   // from the eye (the translation cancels)
    float len = min(length(pp), sky ? 24.0 : 40.0);
    vec3 dir = normalize(pp);
    vec3 s0 = (shadowProjection * (shadowModelView * vec4(0.0, 0.0, 0.0, 1.0))).xyz;
    vec3 s1 = (shadowProjection * (shadowModelView * vec4(dir * len, 1.0))).xyz;
    vec3 acc = vec3(0.0);
#if OLD_HALLS > 0 && !defined NETHER && !defined END
    float hall = hallAmount();
    float tmH = hall > 0.0 ? mod(frameTimeCounter, 3600.0) : 0.0;
    // shut in under Old Halls there is no sun to march for (their shafts of light are composite's own): skip it all
    float hallShut = hall * (1.0 - smoothstep(0.15, 0.85, eyeBrightnessSmooth.y / 240.0));
    if (hallShut > 0.995) return vec3(0.0);
#endif
    for (int i = 0; i < LIGHT_RAY_SAMPLES; i++) {
        float t = (float(i) + noise) / float(LIGHT_RAY_SAMPLES);
        t *= t;                                          // closer samples nearer the eye, where shafts are seen best
        vec3 sp = distortShadow(mix(s0, s1, t)) * 0.5 + 0.5;
        if (any(lessThan(sp.xy, vec2(0.0))) || any(greaterThan(sp.xy, vec2(1.0)))) { acc += 1.0; continue; }
        sp.z -= 0.0002;
        float lit = texture(shadowtex1, sp);
    #if OLD_HALLS > 0 && !defined NETHER && !defined END
        float dustMul = 1.0;
        if (hall > 0.0 && lit > 0.0) {
            // Slowly floating dust and mist wisps evaluated along the same shadow-ray march
            float dS = t * len;
            vec3 wpD = cameraPosition + dir * dS;
            float wisp = valueNoise3D(wpD * 0.36 + vec3(tmH * 0.055, -tmH * 0.032, tmH * 0.042));
            float mote = 0.0;
            if (dS < 26.0) {
                float fn = valueNoise3D(wpD * 1.55 + vec3(-tmH * 0.075, -tmH * 0.055, tmH * 0.048));
                mote = smoothstep(0.60, 0.90, fn) * (1.0 - smoothstep(14.0, 26.0, dS)) * 0.75;
            }
            dustMul = mix(1.0, mix(0.65, 1.38, wisp) + mote, hall);
        }
    #endif
    #ifdef LIGHT_RAYS_GLASS
        if (lit > 0.0) {
            float litAll = texture(shadowtex0, sp);
            if (litAll < lit) {
                // stained glass (or ice, water) between here and the light: its colour filters the light
                vec4 g = texture(shadowcolor0, sp.xy);
                vec3 filt = min(toLinear(mix(vec3(1.0), g.rgb, clamp(g.a * 1.5, 0.0, 1.0))) * 1.6, vec3(1.0));
                vec3 sampleLit = filt * (lit - litAll) + litAll;
            #if OLD_HALLS > 0 && !defined NETHER && !defined END
                sampleLit *= dustMul;
            #endif
                acc += sampleLit;
                continue;
            }
        }
    #endif
    #if OLD_HALLS > 0 && !defined NETHER && !defined END
        acc += lit * dustMul;
    #else
        acc += lit;
    #endif
    }
    acc *= len / float(LIGHT_RAY_SAMPLES);   // lit length, in blocks

    vec3 L = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
    float cosA = dot(dir, L);
    float phase = 0.35 + 2.5 * pow(0.5 + 0.5 * cosA, 6.0);   // brighter looking toward the light (forward scatter)
    float eyeSky = eyeBrightnessSmooth.y / 240.0;
    float enclosed = 1.0 - smoothstep(0.15, 0.85, eyeSky);
    float density = mix(0.0015 + 0.002 * rainStrength, 0.014, enclosed);
    // weaker while the sun or moon is right on the horizon (the light goes flat and orange, shafts would be a wall)
    float h = getSunHeight();
    float up = smoothstep(0.0, 0.08, abs(h));
    vec3 rayLight = getDirectLightColor();
#if OLD_HALLS > 0 && !defined NETHER && !defined END
    if (hall > 0.0) {
        phase = mix(phase, 0.62 + 2.2 * pow(0.5 + 0.5 * cosA, 4.0), hall);
        density = mix(density, mix(0.0035 + 0.002 * rainStrength, 0.007, enclosed), hall);
        float nightBoost = mix(1.0, 2.2, getNightFactor(h) * hall);
        rayLight = max(rayLight * nightBoost, getAmbientColor() * vec3(0.75, 0.95, 0.90) * 0.42 * hall * enclosed);
        rayLight *= mix(vec3(1.0), vec3(0.86, 0.98, 0.93), hall * 0.50);
        density *= 1.0 - hallShut;
    }
#endif
#if GOLDEN_GROVE > 0 && !defined NETHER && !defined END
    float gk = groveK() * (1.0 - enclosed);
    density *= 1.0 - 0.88 * gk * smoothstep(-0.2, 0.7, cosA);   // thinner toward the sun (the fan has that), full elsewhere
    phase = mix(phase, max(phase, 0.9), gk);
#endif
    return acc * density * phase * up * rayLight * LIGHT_RAYS_STRENGTH;
}
#if GOLDEN_GROVE > 0 && !defined NETHER && !defined END
// Golden Grove: sunbeams fanning out from the sun. A fan of soft rays round it (more in the air of far things than on
// what is close), cut where leaves and ridges stand between a pixel and the sun (8 depth taps toward it on screen).
vec3 groveBeams(vec3 viewPos, bool sky, float noise) {
    float h = getSunHeight();
    float eyeSky = eyeBrightnessSmooth.y / 240.0;
    if (h <= 0.0 || eyeSky <= 0.0) return vec3(0.0);
    vec2 sunUV = viewToScreen(sunPosition).xy;
    vec2 aspect = vec2(viewWidth / viewHeight, 1.0);
    vec2 from = (texcoord - sunUV) * aspect;
    float r = length(from);
    float fall = exp(-r * 1.35);
    if (fall < 0.05) return vec3(0.0);
    vec2 delta = (sunUV - texcoord) / 8.0 * 0.9;
    vec2 coord = texcoord + delta * noise;
    float lit = 0.0, weight = 1.0;
    for (int i = 0; i < 8; i++) {
        if (coord.x > 0.0 && coord.x < 1.0 && coord.y > 0.0 && coord.y < 1.0) {
            float open = step(1.0, texture(depthtex0, coord).r);
        #ifdef DISTANT_HORIZONS
            open *= step(1.0, texture(dhDepthTex0, coord).r);
        #endif
            lit += open * weight;
        }
        weight *= 0.9;
        coord += delta;
    }
    float ang = atan(from.y, from.x);
    float fan = valueNoise(vec2(ang * 11.0 + 7.3, frameTimeCounter * 0.04)) * 0.65
              + valueNoise(vec2(ang * 27.0, 3.1 - frameTimeCounter * 0.03)) * 0.35;
    fan = smoothstep(0.45, 0.76, fan);
    float air = sky ? 0.45 : smoothstep(8.0, 70.0, length(viewPos));
    float ray = fan * air * (0.45 + 0.55 * lit / 5.7) * smoothstep(0.02, 0.18, r) + lit / 5.7 * 0.05;
    vec3 tint = mix(vec3(1.0, 0.78, 0.54), vec3(1.0, 0.90, 0.68), groveHigh(h));
    return tint * ray * fall * eyeSky * smoothstep(0.0, 0.06, h) * mix(0.40, 0.18, groveHigh(h));
}
#endif
#endif

#ifdef GODRAYS
/* RENDERTARGETS: 0,3,4 */
layout(location = 0) out vec4 outColor;
layout(location = 1) out vec4 outState;
layout(location = 2) out vec4 outRays;
#else
/* RENDERTARGETS: 3,4 */
layout(location = 0) out vec4 outState;
layout(location = 1) out vec4 outRays;
#endif

void main() {
#ifdef GODRAYS
    vec4 src = texture(colortex0, texcoord);
    vec3 color = src.rgb;
#endif

    // texel (0,0) of colortex3 remembers whether Distant Horizons' far land is on screen (composite.glsl fades the
    // world's edge by it): 16 spots across the lower two thirds of the screen; on within ~0.4 s, off only after ~6 s
    float state = texelFetch(colortex3, ivec2(0), 0).r;
    if (gl_FragCoord.x < 1.0 && gl_FragCoord.y < 1.0) {
        float target = 0.0;
    #ifdef DISTANT_HORIZONS
        int hits = 0;
        for (int i = 0; i < 16; i++) {
            vec2 sp = vec2((float(i) + 0.5) / 16.0, 0.12 + 0.55 * fract(float(i) * 0.618));
            if (texture(dhDepthTex0, sp).r < 1.0) hits++;
        }
        target = hits >= 2 ? 1.0 : 0.0;
    #endif
        float dt = clamp(frameTime, 0.0, 0.25);
        float rate = target > state ? 1.0 - exp(-dt / 0.15) : 1.0 - exp(-dt / 2.0);
        state = clamp(mix(state, target, rate), 0.0, 1.0);
    }
    outState = vec4(state, 0.0, 0.0, 1.0);

    outRays = vec4(0.0);
#ifdef HAS_LIGHT_RAYS
    float rDepth = texture(depthtex0, texcoord).r;
    if (isEyeInWater == 0 && rDepth >= 0.56) {   // not the hand, not under water
        vec3 rView = screenToView(texcoord, rDepth >= 1.0 ? 0.9999 : rDepth);
        outRays = vec4(lightRays(rView, rDepth >= 1.0, ign(gl_FragCoord.xy)), 1.0);
    #if GOLDEN_GROVE > 0 && !defined NETHER && !defined END
        float gk = groveK();
        if (gk > 0.0 && sunPosition.z < 0.0) outRays.rgb += groveBeams(rView, rDepth >= 1.0, ign(gl_FragCoord.xy)) * gk;
    #endif
    }
#endif

#ifdef GODRAYS
#if !defined NETHER && !defined END
    if (isEyeInWater == 0 && shadowLightPosition.z < 0.0) {
        vec2 lightUV = viewToScreen(shadowLightPosition).xy;
        const int SAMPLES = GODRAY_SAMPLES;   // dithered, so 7 looks like 10 and costs less on every pixel
        float decay = pow(0.875, 7.0 / float(SAMPLES));   // the same fade along the ray at any sample count
        vec2 delta = (lightUV - texcoord) / float(SAMPLES) * 0.85;
        vec2 coord = texcoord + delta * ign(gl_FragCoord.xy);

        float rays = 0.0;
        float weight = 1.0;
        for (int i = 0; i < SAMPLES; i++) {
            if (coord.x > 0.0 && coord.x < 1.0 && coord.y > 0.0 && coord.y < 1.0) {
            #ifdef DISTANT_HORIZONS
                rays += step(1.0, texture(depthtex0, coord).r) * step(1.0, texture(dhDepthTex0, coord).r) * weight;   // far LOD land blocks the sun too
            #else
                rays += step(1.0, texture(depthtex0, coord).r) * weight;
            #endif
            }
            weight *= decay;
            coord += delta;
        }
        rays /= float(SAMPLES);

        vec2 aspect = vec2(viewWidth / viewHeight, 1.0);
        float falloff = exp(-length((texcoord - lightUV) * aspect) * 2.2);
        float h = getSunHeight();
        float strength = (0.35 + getSunsetFactor(h) * 0.9) * (h > 0.0 ? 1.0 : 0.4);
        float eyeSky = eyeBrightnessSmooth.y / 240.0;

        color += getDirectLightColor() * rays * falloff * strength * eyeSky * 0.35 * GODRAY_STRENGTH;
    }
#endif
#endif

#ifdef GODRAYS
    if (any(isnan(color)) || any(isinf(color))) color = vec3(0.0);
    color = max(color, 0.0);
    // limit very bright pixels (sun sparkles etc.) so the bloom can't turn them into squares
    float lum = luminance(color);
    if (lum > 12.0) color *= 12.0 / lum;
    outColor = vec4(color, src.a);   // alpha: where the light pillars start (composite.glsl), passed on to final.glsl
#endif
}

#endif
