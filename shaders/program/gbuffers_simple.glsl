// ADDED_LIGHT: glowing pictures drawn as added light (eyes, beams, lamps): kept apart in colortex5, see below.
// BASIC: untextured lines (block outline, leads). GLINT: enchant glint. Otherwise: spider eyes, beacon beams.
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"

#ifdef VERTEX

out vec2 texcoord;
out vec4 glcolor;
#ifdef ADDED_LIGHT
out vec3 playerPos;
#endif

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    glcolor = gl_Color;
#ifdef ADDED_LIGHT
    playerPos = (gbufferModelViewInverse * gl_ModelViewMatrix * gl_Vertex).xyz;
#endif
    gl_Position = ftransform();
}

#endif

#ifdef FRAGMENT

uniform sampler2D gtexture;

in vec2 texcoord;
in vec4 glcolor;

#ifdef ADDED_LIGHT
in vec3 playerPos;
/* RENDERTARGETS: 0,5 */
layout(location = 0) out vec4 outColor;
layout(location = 1) out vec4 outLight;
#else
/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;
#endif

void main() {
#ifdef BASIC
    outColor = vec4(toLinear(glcolor.rgb), glcolor.a);
#else
    vec4 c = texture(gtexture, texcoord) * glcolor;
    if (c.a < 0.01) discard;
    #ifdef GLINT
    outColor = vec4(toLinear(c.rgb), c.a);
    #else
    outColor = vec4(toLinear(c.rgb) * 1.8, c.a);
        #ifdef ADDED_LIGHT
    // This light writes no depth, so over the sea composite took it for part of the sea bed and dimmed it by all the water
    // behind it: beams and lamps went out wherever they crossed water. Light above the sea goes to a picture of its own,
    // which composite adds once the water is painted. What glows below the surface stays part of the water.
    if (isEyeInWater == 0 && playerPos.y + cameraPosition.y > 62.9) {
        // the air between here and there, for this light and not for what lies behind it
        float air = exp(-max(length(playerPos) - 150.0, 0.0) * 0.0018 * (1.0 + 2.0 * rainStrength));
        outLight = vec4(outColor.rgb * air, c.a);
        outColor = vec4(0.0);
    } else outLight = vec4(0.0);
        #endif
    #endif
#endif
}

#endif
