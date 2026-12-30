uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform mat4 shadowModelView;
uniform mat4 shadowModelViewInverse;
uniform mat4 shadowProjection;

uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform vec3 upPosition;
uniform vec3 shadowLightPosition;
uniform vec3 cameraPosition;
uniform vec3 fogColor;

uniform float frameTimeCounter;
uniform float rainStrength;
uniform float thunderStrength;   // Iris: 0..1 in a thunderstorm (0 if the loader doesn't provide it)
uniform float nightVision;
uniform float viewWidth;
uniform float viewHeight;
uniform float near;
uniform float far;

uniform int isEyeInWater;
uniform int frameCounter;
uniform int worldTime;
uniform ivec2 eyeBrightnessSmooth;

// Custom (shaders.properties): 1 in snowy biomes, 0 in mild ones, below 0 in hot ones (deserts, savannas); eased
// over several seconds, so crossing a biome border fades snow, frost and the aurora in and out.
uniform float hearthCold;
// Custom (shaders.properties): 1 while you move across the ground faster than walking (sprinting), eased.
uniform float hearthPace;
// Custom (shaders.properties): how much it has been snowing lately (rainStrength built up over ~1.5 minutes and
// fading over ~5 after the weather clears), for Snow Cover.
uniform float hearthSnowfall;
// Custom (shaders.properties): smoothed biome mood signal (0..1).
uniform float hHall;
// Custom (shaders.properties): the same for the golden light of some places.
uniform float hGrove;
