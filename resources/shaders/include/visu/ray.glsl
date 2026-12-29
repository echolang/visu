/**
 * Tracing visu::graphics::RayScene: the frame's top level (set 2, binding 12, `bindAccel`) and
 * the bank's tables a hit reads back through. Every ray tracing feature traces through these.
 *
 * A candidate hit on a geometry that is not opaque is judged here: one that casts no shadow lets
 * the ray pass, a cut-out one runs its material's alpha test at the hit's uv (barycentrics over
 * the three corners the bank's indices name in the arena's words). A kernel has no screen
 * derivatives, so the mip comes from the ray's footprint at the hit: the caller's `spread` (the
 * cone's width in metres per metre travelled: the sun disk's for a shadow ray, a pixel's for a
 * camera ray) times the distance, over a texel density no cut-out card exceeds. Opaque
 * geometries never reach the loop.
 *
 * The includer enables GL_EXT_ray_query and GL_EXT_nonuniform_qualifier, includes
 * visu/bindless.glsl and visu/material_table.glsl (the material table at binding 8), binds the
 * bank's tables at bindings 4 to 7 (`RaySceneData.bind` in Echo) and the texture table as set 3.
 * Binding 11 is the terrain's heightfield (visu/ray_height.glsl, `ray_height_hit`), which the
 * top level never holds. Bindings 0 to 3, 9 and 10 are its own, writable images from 16.
 */
#ifndef VISU_RAY_GLSL
#define VISU_RAY_GLSL

#include "visu/scene.glsl"
#include "visu/ray_mask.glsl"
#include "visu/ray_height.glsl"

layout(set = 2, binding = 12) uniform accelerationStructureEXT u_rayScene;

// RayBottomGpu: x, y the handle, z first geometry row, w geometries
struct RayBottom {
    uvec4 meta;
};

// RayGeometryGpu: x material, y first index, z the model's first arena word, w stride | flags;
// then x its mean colour and how much of it is there, y RAY_LOOK_* (visu/ray_surface.glsl)
struct RayGeometry {
    uvec4 meta;
    uvec4 tone;
};

layout(std430, set = 2, binding = 4) readonly buffer RayBottoms {
    RayBottom rayBottoms[];
};

layout(std430, set = 2, binding = 5) readonly buffer RayGeometries {
    RayGeometry rayGeometries[];
};

layout(std430, set = 2, binding = 6) readonly buffer RayIndices {
    uint rayIndices[];
};

layout(std430, set = 2, binding = 7) readonly buffer RayWords {
    uint rayWords[];
};

#define RAY_GEOMETRY_STRIDE 0xFFFFu
#define RAY_GEOMETRY_CUTOUT 0x10000u
#define RAY_GEOMETRY_NO_SHADOW 0x20000u

// texels a metre of the densest cut-out texture holds, and the coarsest mip an alpha test takes:
// past it a leaf atlas averages below its cutoff and the whole card goes clear
#ifndef RAY_ALPHA_TEXELS
#define RAY_ALPHA_TEXELS 256.0
#endif
#define RAY_ALPHA_LOD_MAX 4.0

// the cone width per metre this trace's alpha tests sample for (ray_hit_distance)
float g_raySpread = 0.0;

float ray_alpha_lod(float t)
{
    return clamp(log2(max(t * g_raySpread * RAY_ALPHA_TEXELS, 1.0)), 0.0, RAY_ALPHA_LOD_MAX);
}

vec2 ray_word_uv(uint word)
{
    return vec2(uintBitsToFloat(rayWords[word + SCENE_WORD_UV]), uintBitsToFloat(rayWords[word + SCENE_WORD_UV + 1u]));
}

// whether the candidate the query stands on blocks light
bool ray_candidate_blocks(rayQueryEXT q)
{
    uint bottom = rayQueryGetIntersectionInstanceCustomIndexEXT(q, false);
    uint geometry = rayQueryGetIntersectionGeometryIndexEXT(q, false);
    RayGeometry g = rayGeometries[rayBottoms[bottom].meta.z + geometry];
    uint flags = g.meta.w;
    if ((flags & RAY_GEOMETRY_NO_SHADOW) != 0u) {
        return false;
    }

    if ((flags & RAY_GEOMETRY_CUTOUT) == 0u) {
        return true;
    }

    uint prim = uint(rayQueryGetIntersectionPrimitiveIndexEXT(q, false));
    vec2 b = rayQueryGetIntersectionBarycentricsEXT(q, false);
    uint stride = flags & RAY_GEOMETRY_STRIDE;
    uint first = g.meta.y + prim * 3u;
    uint base = g.meta.z;
    vec2 uv0 = ray_word_uv(base + rayIndices[first] * stride);
    vec2 uv1 = ray_word_uv(base + rayIndices[first + 1u] * stride);
    vec2 uv2 = ray_word_uv(base + rayIndices[first + 2u] * stride);
    vec2 uv = uv0 * (1.0 - b.x - b.y) + uv1 * b.x + uv2 * b.y;

    float lod = ray_alpha_lod(rayQueryGetIntersectionTEXT(q, false));
    return !table_alpha_cutout_lod(materials[g.meta.x], uv, lod);
}

// the nearest casting hit in [tmin, tmax] along `dir`, or -1 when nothing blocks; `spread` is
// the cone width per metre its alpha tests sample for
float ray_hit_distance(vec3 origin, vec3 dir, float tmin, float tmax, uint mask, float spread)
{
    g_raySpread = spread;
    rayQueryEXT q;
    rayQueryInitializeEXT(q, u_rayScene, gl_RayFlagsNoneEXT, mask, origin, tmin, dir, tmax);
    while (rayQueryProceedEXT(q)) {
        if (rayQueryGetIntersectionTypeEXT(q, false) == gl_RayQueryCandidateIntersectionTriangleEXT && ray_candidate_blocks(q)) {
            rayQueryConfirmIntersectionEXT(q);
        }
    }

    if (rayQueryGetIntersectionTypeEXT(q, true) == gl_RayQueryCommittedIntersectionTriangleEXT) {
        return rayQueryGetIntersectionTEXT(q, true);
    }

    return -1.0;
}

// whether anything the mask names stands between; the first thing met ends the trace. `cull` is
// gl_RayFlagsCullNoOpaqueEXT for solid geometry alone, 0 to run the alpha tests
bool ray_blocked(vec3 origin, vec3 dir, float tmin, float tmax, uint mask, uint cull, float spread)
{
    g_raySpread = spread;
    rayQueryEXT q;
    rayQueryInitializeEXT(q, u_rayScene, gl_RayFlagsTerminateOnFirstHitEXT | cull, mask, origin, tmin, dir, tmax);
    while (rayQueryProceedEXT(q)) {
        if (cull == 0u && rayQueryGetIntersectionTypeEXT(q, false) == gl_RayQueryCandidateIntersectionTriangleEXT && ray_candidate_blocks(q)) {
            rayQueryConfirmIntersectionEXT(q);
        }
    }

    return rayQueryGetIntersectionTypeEXT(q, true) == gl_RayQueryCommittedIntersectionTriangleEXT;
}

#endif
