// Golden Grove sunbeams: a fan of soft rays round the low sun, worked out at a quarter of the screen's width and height
// (size.buffer.colortex7 in shaders.properties) and laid over the picture by final.glsl, which softens them and gives
// them only to the air of far things. Where the mood is off this pass writes nothing and returns at once.
/*
const int colortex7Format = RGBA16F;
*/
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"

#ifdef VERTEX
out vec2 texcoord;
void main() {
    gl_Position = ftransform();
    texcoord = gl_MultiTexCoord0.xy;
    // no golden light here: draw nothing at all (the picture stays cleared, which is what the pass would write)
#if GOLDEN_GROVE > 1 && defined LIGHT_RAYS && defined SHADOWS && !defined NETHER && !defined END
    if (hGrove <= 0.0005 || sunPosition.z >= 0.0 || isEyeInWater != 0)
#endif
        gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
}
#endif

#ifdef FRAGMENT

in vec2 texcoord;
uniform sampler2D depthtex0;
#ifdef DISTANT_HORIZONS
uniform sampler2D dhDepthTex0;
#endif
#include "/lib/sky.glsl"

/* RENDERTARGETS: 7 */
layout(location = 0) out vec4 outBeams;   // r: the rays (for the air of far things), g: a faint veil (for all)

void main() {
    outBeams = vec4(0.0);
#if GOLDEN_GROVE > 1 && defined LIGHT_RAYS && defined SHADOWS && !defined NETHER && !defined END
    if (groveK() <= 0.0 || sunPosition.z >= 0.0 || isEyeInWater != 0 || getSunHeight() <= 0.0) return;
    vec2 sunUV = viewToScreen(sunPosition).xy;
    vec2 from = (texcoord - sunUV) * vec2(viewWidth / viewHeight, 1.0);
    float r = length(from);
    float fall = exp(-r * 1.35);
    if (fall < 0.05) return;                       // the sun far out of view: no rays here
    float ang = atan(from.y, from.x);
    float fan = valueNoise(vec2(ang * 11.0 + 7.3, frameTimeCounter * 0.04)) * 0.65
              + valueNoise(vec2(ang * 27.0, 3.1 - frameTimeCounter * 0.03)) * 0.35;
    fan = smoothstep(0.45, 0.76, fan);
    // cut where leaves and ridges stand between here and the sun (8 depth taps toward it on screen)
    vec2 delta = (sunUV - texcoord) / 8.0 * 0.9;
    vec2 coord = texcoord + delta * ign(gl_FragCoord.xy);
    float lit = 0.0, weight = 1.0;
    for (int i = 0; i < 8; i++) {
        if (coord.x > 0.0 && coord.x < 1.0 && coord.y > 0.0 && coord.y < 1.0) {
            float open = step(1.0, texture(depthtex0, coord).r);
        #ifdef DISTANT_HORIZONS
            if (open > 0.0) open = step(1.0, texture(dhDepthTex0, coord).r);   // far LOD land blocks the sun too
        #endif
            lit += open * weight;
        }
        weight *= 0.9;
        coord += delta;
    }
    lit /= 5.7;                                    // the sum of the weights
    outBeams = vec4(fan * (0.45 + 0.55 * lit) * smoothstep(0.02, 0.18, r) * fall, lit * 0.05 * fall, 0.0, 1.0);
#endif
}
#endif
