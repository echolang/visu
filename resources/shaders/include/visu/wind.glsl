/**
 * The scene's one wind (visu::graphics::Wind): its uniform, its noise tile, and how tall things and
 * leaves move in it. The includer may name the uniform slot (VISU_WIND_SLOT) and the texture slot
 * (VISU_WIND_MAP). The tile's channels: r the gust fronts, g flutter, b still patches, a the fronts
 * without their fine octaves, as a crown feels them.
 */
#ifndef VISU_WIND_GLSL
#define VISU_WIND_GLSL

#ifndef VISU_WIND_SLOT
#define VISU_WIND_SLOT 1
#endif
#ifndef VISU_WIND_MAP
#define VISU_WIND_MAP 6
#endif

layout(std140, set = 0, binding = VISU_WIND_SLOT) uniform WindUniforms {
    // xy unit direction along x and z, z strength (0 calm), w seconds since last frame's wind
    vec4 u_wind;
    // xy scroll in tiles, z one over a tile's metres, w flutter phase in radians
    vec4 u_wind_tile;
    // xy last frame's scroll, z the place in a round (Wind WIND_ROUND) 0..1, w last frame's
    vec4 u_wind_before;
};

layout(set = 1, binding = VISU_WIND_MAP) uniform sampler2D map_wind;

// what blows at world `at` (x, z) now
vec4 wind_field(vec2 at)
{
    return textureLod(map_wind, at * u_wind_tile.z - u_wind_tile.xy, 0.0);
}

// how much of a gust a crown at `at` stands in, now and last frame
float wind_gust(vec2 at)
{
    return wind_field(at).a;
}

float wind_gust_before(vec2 at)
{
    return textureLod(map_wind, at * u_wind_tile.z - u_wind_before.xy, 0.0).a;
}

float wind_sine(float turns)
{
    return sin(fract(turns) * 6.28318530718);
}

// metres sideways (x, z) per metre of height for something rooted at `root` with `sway` its share
// in a full gust, `cycles` its swings in a round, in gust `gust` at `time` of the round
vec2 wind_lean(vec2 root, float sway, float cycles, float gust, float time)
{
    float own = fract(root.x * 0.1731 + root.y * 0.3179);
    float swing = 0.4 + 0.6 * gust;
    float along = 0.25 + 0.5 * gust + 0.25 * swing * wind_sine(cycles * time + own);
    float across = 0.15 * swing * wind_sine((cycles + 5.0) * time + own * 7.0);
    vec2 way = u_wind.xy;
    return (way * along + vec2(-way.y, way.x) * across) * (sway * u_wind.z);
}

#endif
