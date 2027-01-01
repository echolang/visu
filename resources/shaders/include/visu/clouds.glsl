/**
 * The cloud layer (visu::graphics::Clouds): how dense the air is at a point of it. One function
 * for the march behind the scene and for the shadow map, so a shadow always lies under its cloud.
 *
 * The layer repeats every tile (`u_cloud_layer.z` is one over its side): a map from above says
 * where a cloud stands and how tall it is, a volume of lumps cuts it out, a finer one frays its
 * edge. Every table repeats a whole number of times in the tile, so the shadow map of one tile
 * covers the land. The wind moves all of it at once.
 *
 * The volumes are 2D arrays that wrap both ways. A layer holds its own slice in one channel and
 * the slice above it in the next, so one fetch blends all three axes.
 *
 * The includer names the slots: VISU_CLOUD_SLOT, VISU_CLOUD_MAP_SLOT, VISU_CLOUD_SHAPE_SLOT and,
 * for `cloud_detail`, VISU_CLOUD_DETAIL_SLOT. Mirrors visu::graphics::CloudUniforms.
 */
#ifndef VISU_CLOUDS_GLSL
#define VISU_CLOUDS_GLSL

layout(std140, set = 0, binding = VISU_CLOUD_SLOT) uniform CloudUniforms {
    // last frame's unjittered projection-view
    mat4 u_cloud_previous;
    // x base height, y thickness (m), z one over the tile's side, w share of the sky covered
    vec4 u_cloud_layer;
    // x extinction (1/m), y how deep the lumps cut, z how deep the fine ones do, w sharpness
    vec4 u_cloud_shape;
    // xy metres the wind has carried the tile, z metres the fine lumps have risen, w how much of the
    // layer is one flat sheet (visu::graphics::cloudSheet)
    vec4 u_cloud_wind;
    // xyz unit vector towards the light, w forward anisotropy
    vec4 u_cloud_to_light;
    // rgb irradiance of that light at the clouds, w gain standing in for light scattered often
    vec4 u_cloud_light;
    // rgb light from the sky above, w planet radius
    vec4 u_cloud_above;
    // rgb light from the land below, w metres after which clouds are gone in the distance
    vec4 u_cloud_below;
    // xyz where the clouds are seen from, w this frame's jitter
    vec4 u_cloud_eye;
    // xyz where they were seen from last frame, w 1 when the history can be read
    vec4 u_cloud_eye_before;
    // xyz last frame's eye itself
    vec4 u_cloud_camera_before;
    // xy metres of wind since last frame, z share of a fresh texel
    vec4 u_cloud_drift;
    // xy the history's size, zw the march's
    vec4 u_cloud_size;
    // x steps along the view, y steps towards the light, zw the texel of each block marched now
    vec4 u_cloud_march;
};

// repeats of the volumes in a tile, whole so the tile joins itself; mirrors CLOUD_SHAPE_REPEAT /
// CLOUD_DETAIL_REPEAT in visu::graphics
const float CLOUD_SHAPE_REPEAT = 5.0;
const float CLOUD_DETAIL_REPEAT = 40.0;
// slices of the volumes; mirrors CLOUD_SHAPE_SLICES / CLOUD_DETAIL_SLICES
const float CLOUD_SHAPE_SLICES = 64.0;
const float CLOUD_DETAIL_SLICES = 32.0;

layout(set = 1, binding = VISU_CLOUD_MAP_SLOT) uniform sampler2D u_cloud_map;
layout(set = 1, binding = VISU_CLOUD_SHAPE_SLOT) uniform sampler2DArray u_cloud_lumps;

// a volume at `uvw` (repeating): the two slices round it, blended, of both kinds it holds
vec2 cloud_volume(sampler2DArray volume, vec3 uvw, float slices, float lod)
{
    float z = fract(uvw.z) * slices;
    float k = min(floor(z), slices - 1.0);
    vec4 s = textureLod(volume, vec3(uvw.xy, k), lod);
    return mix(s.xz, s.yw, z - k);
}

/**
 * The map from above at world `at`: x how far inside a cloud it is, under 0 outside one, 1 at the
 * middle of the biggest; y how tall that one grows, 0 to 1.
 */
vec2 cloud_place(vec2 at)
{
    vec2 m = textureLod(u_cloud_map, (at - u_cloud_wind.xy) * u_cloud_layer.z, 0.0).rg;
    // steep at the rim, so a cloud has a side and not a brim
    vec2 place = vec2(min((m.x - 1.0 + u_cloud_layer.w) * 1.5 / max(u_cloud_layer.w, 0.05), 1.0), m.y);
    if (u_cloud_wind.w > 0.0) {
        // a sheet stands everywhere, a little deeper here than there
        place.x = max(place.x, u_cloud_wind.w * (0.62 + 0.38 * m.y));
    }
    return place;
}

/**
 * How far inside the cloud's lumpy skin world `at` is, a share `h` of the way up the layer: 0 or
 * less outside, before the fine lumps fray it.
 */
float cloud_depth(vec3 at, float h, vec2 place, float lod)
{
    // a dome over a flat base: the farther in, the higher the cloud reaches
    float up = h / mix(mix(0.30, 1.0, place.y), 1.0, u_cloud_wind.w);
    float inside = place.x - up * up;
    if (inside <= 0.0 || h <= 0.0) {
        return 0.0;
    }
    vec3 uvw = vec3(at.xz - u_cloud_wind.xy, at.y) * (u_cloud_layer.z * CLOUD_SHAPE_REPEAT);
    vec2 lumps = cloud_volume(u_cloud_lumps, uvw, CLOUD_SHAPE_SLICES, lod);
    // the base is where the air reaches its dew point: nearly flat, lumps cut it less
    float cut = (1.0 - mix(lumps.x, lumps.y, 0.40)) * u_cloud_shape.y;
    return inside - cut * mix(0.6, 1.0, smoothstep(0.0, 0.15, h));
}

/**
 * Density, 0 to 1, from a depth inside the skin.
 */
float cloud_density(float depth, float h)
{
    return clamp(depth * u_cloud_shape.w, 0.0, 1.0) * smoothstep(0.0, 0.11, h);
}

#ifdef VISU_CLOUD_DETAIL_SLOT
layout(set = 1, binding = VISU_CLOUD_DETAIL_SLOT) uniform sampler2DArray u_cloud_fine;

/**
 * What the fine lumps take off that depth: wisps at the base, small lumps above it.
 */
float cloud_fray(vec3 at, float h, float lod)
{
    vec3 uvw = vec3(at.xz - u_cloud_wind.xy, at.y - u_cloud_wind.z) * (u_cloud_layer.z * CLOUD_DETAIL_REPEAT);
    float fine = cloud_volume(u_cloud_fine, uvw, CLOUD_DETAIL_SLICES, lod).x;
    return mix(fine, 1.0 - fine, clamp(h * 6.0, 0.0, 1.0)) * u_cloud_shape.z;
}
#endif

#endif
