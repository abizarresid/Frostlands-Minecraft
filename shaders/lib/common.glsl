// Block ids from block.properties
#define ID_PLANT      10001
#define ID_LEAVES     10002
#define ID_WATER      10003
#define ID_PLANT_TOP  10004
#define ID_EMISSIVE   10005
#define ID_WATER_PLANT 10006
#define ID_ICE        10007
#define ID_LAVA       10008
#define ID_TWINKLE    10009   // Christmas lights: glow like ID_EMISSIVE, and twinkle at night
#define ID_NO_SNOW    10010   // never snow-covered: glass, rails, redstone, paths, farmland, real snow
#define ID_FIRE       10011   // fire and lit campfires: glow like ID_EMISSIVE, and give off heat

const vec3 TORCH_COLOR = vec3(1.0, 0.56, 0.26);

vec3 toLinear(vec3 c) { return pow(max(c, 0.0), vec3(2.2)); }
float luminance(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float valueNoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float valueNoise3D(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    vec3 u = f * f * (3.0 - 2.0 * f);
    float a = mix(hash13(i),                    hash13(i + vec3(1.0, 0.0, 0.0)), u.x);
    float b = mix(hash13(i + vec3(0.0, 1.0, 0.0)), hash13(i + vec3(1.0, 1.0, 0.0)), u.x);
    float c = mix(hash13(i + vec3(0.0, 0.0, 1.0)), hash13(i + vec3(1.0, 0.0, 1.0)), u.x);
    float d = mix(hash13(i + vec3(0.0, 1.0, 1.0)), hash13(i + vec3(1.0, 1.0, 1.0)), u.x);
    return mix(mix(a, b, u.y), mix(c, d, u.y), u.z);
}

// Interleaved gradient noise, used to dither ray marches
float ign(vec2 fragCoord) {
    return fract(52.9829189 * fract(dot(fragCoord, vec2(0.06711056, 0.00583715))));
}

vec3 screenToView(vec2 uv, float depth) {
    vec4 p = gbufferProjectionInverse * vec4(vec3(uv, depth) * 2.0 - 1.0, 1.0);
    return p.xyz / p.w;
}

vec3 viewToScreen(vec3 viewPos) {
    vec4 p = gbufferProjection * vec4(viewPos, 1.0);
    return (p.xyz / p.w) * 0.5 + 0.5;
}

// Pack a unit normal into two 0..1 numbers (octahedral encoding)
vec2 encodeNormal(vec3 n) {
    n /= abs(n.x) + abs(n.y) + abs(n.z);
    vec2 e = n.z >= 0.0 ? n.xy : (1.0 - abs(n.yx)) * vec2(n.x >= 0.0 ? 1.0 : -1.0, n.y >= 0.0 ? 1.0 : -1.0);
    return e * 0.5 + 0.5;
}

vec3 decodeNormal(vec2 e) {
    e = e * 2.0 - 1.0;
    vec3 n = vec3(e, 1.0 - abs(e.x) - abs(e.y));
    float t = max(-n.z, 0.0);
    n.x += n.x >= 0.0 ? -t : t;
    n.y += n.y >= 0.0 ? -t : t;
    return normalize(n);
}

// Shadow map distortion: more resolution near the player
vec3 distortShadow(vec3 p) {
    float d = length(p.xy);
    p.xy /= d * 0.88 + 0.12;
    p.z *= 0.25;
    return p;
}

// Old Halls mood weight (0..1); returns 0 when off or outside matching biome.
float hallAmount() {
#if OLD_HALLS == 0 || defined NETHER || defined END
    return 0.0;
#else
    if (hHall <= 0.0005) return 0.0;
    float w = clamp(hHall, 0.0, 1.0);
    #if OLD_HALLS == 1
    w *= 0.55;
    #endif
    return w;
#endif
}
