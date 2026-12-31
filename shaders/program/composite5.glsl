// The note for the waterfall mist (lib/mist.glsl), at a quarter of the screen's width and height (size.buffer.colortex6):
// at the foot of each falling sheet of two blocks or more, r how much mist starts there, g its distance/128, b the height
// it lands at (from the eye, /64 + 0.5), a how lit it is/4, each times r, so that any blurred mip level still gives them
// back. Each texel stands for 4x4 pixels and looks at four of them, one in every row and column; where none of the four
// is falling water it costs four texel reads. (Until v1.8.9 composite wrote this on every pixel of the screen.)
/*
const int colortex6Format = RGBA16;
*/
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"

#ifdef VERTEX
out vec2 texcoord;
void main() {
    gl_Position = ftransform();
    texcoord = gl_MultiTexCoord0.xy;
#ifdef HAS_FALL_MIST
    if (isEyeInWater != 0)
#endif
        gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
}
#endif

#ifdef FRAGMENT

in vec2 texcoord;

/* RENDERTARGETS: 6 */
layout(location = 0) out vec4 outMist;

#ifdef HAS_FALL_MIST
uniform sampler2D colortex1;
uniform sampler2D colortex2;
uniform sampler2D depthtex0;
#include "/lib/sky.glsl"
#include "/lib/shadows.glsl"
#include "/lib/lighting.glsl"
#include "/lib/fall.glsl"

vec4 mistNote(ivec2 p) {
    if (texelFetch(colortex2, p, 0).a <= 0.5) return vec4(0.0);
    vec4 data = texelFetch(colortex1, p, 0);
    float depth = texelFetch(depthtex0, p, 0).r;
    if (data.a <= 0.1 || data.a > 0.5 || depth < 0.56 || depth >= 1.0) return vec4(0.0);   // a falling sheet only
    vec3 viewPos = screenToView((vec2(p) + 0.5) / vec2(viewWidth, viewHeight), depth);
    float dist = length(viewPos);
    if (dist >= 96.0) return vec4(0.0);

    // the foot of the fall: exactly what composite works out for this pixel
    vec4 extra = texelFetch(colortex2, p, 0);
    float foam = extra.r;
    vec2 mist = vec2(0.0);
    fallShape(data, viewPos, dist, extra.g, foam, mist);
    float m = clamp(mist.x, 0.0, 1.0) * (1.0 - smoothstep(80.0, 96.0, dist));
    if (m <= 0.0) return vec4(0.0);

    float sky = clamp((data.a - 0.15) / 0.3, 0.0, 1.0);
    float blM = waterB(data).x;
    vec3 lit = getAmbientColor() * sky * 1.05 + getDirectLightColor() * sky * sky * 0.14 + getTorchLight(blM) * 0.3 + waterMinLight(sky);
#if OLD_HALLS > 0 && !defined NETHER && !defined END
    float hall = hallAmount();
    if (hall > 0.0) {
        vec3 hwTorch = HALL_FIRE * (luminance(getTorchLight(blM)) * 0.3 * hallReach(blM));
        vec3 hwMin = vec3(0.006, 0.010, 0.018) + nightVision * vec3(0.25);
        vec3 hallLit = (getAmbientColor() * sky * 1.05 + getDirectLightColor() * sky * sky * 0.14 + hwTorch + hwMin) * 0.50;
        lit = mix(lit, hallLit, hall);
    }
#endif
    return vec4(m, m * dist / 128.0, m * clamp(mist.y / 64.0 + 0.5, 0.0, 1.0), m * clamp(luminance(lit) / 4.0, 0.0, 1.0));
}
#endif

void main() {
    outMist = vec4(0.0);
#ifdef HAS_FALL_MIST
    ivec2 base = ivec2(floor(texcoord * vec2(viewWidth, viewHeight) - 1.5));
    base = clamp(base, ivec2(0), ivec2(viewWidth, viewHeight) - 4);
    outMist = (mistNote(base + ivec2(0, 1)) + mistNote(base + ivec2(2, 0))
             + mistNote(base + ivec2(3, 2)) + mistNote(base + ivec2(1, 3))) * 0.25;
#endif
}
#endif
