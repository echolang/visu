/**
 * visu::graphics::RayScene's top-level instance rows, written in the device's own layout so the
 * build reads them as they are. The includer declares `uint rayRows[]` (a storage buffer) and
 * passes the layout its source was handed (RayWrite.layout):
 *   RAY_ROWS_VULKAN 64 bytes, VkAccelerationStructureInstanceKHR: the world matrix row-major
 *       3x4, custom index (24 bits) and mask (8), shader table offset (24) and flags (8), the
 *       bottom level's device address;
 *   RAY_ROWS_METAL 72 bytes, MTLIndirectAccelerationStructureInstanceDescriptor: the world matrix
 *       column-major packed 4x3, options, mask, function table offset, user id, the bottom level's
 *       resource id.
 * A row names its bottom level by the handle `RayBottom` holds (two words) and carries the bottom
 * row's index as its user id, so a hit finds its geometry rows (visu/ray.glsl).
 */
#ifndef VISU_RAY_ROWS_GLSL
#define VISU_RAY_ROWS_GLSL

#include "visu/ray_mask.glsl"

#define RAY_ROWS_VULKAN 0u
#define RAY_ROWS_METAL 1u

// write row `slot`: world rows `r0..r2` (each vec4 a row of the affine 3x4), bottom level
// `bottom`, user id `user` (the bottom row), `mask` and `options`
void ray_row_write(uint slot, uint rowLayout, vec4 r0, vec4 r1, vec4 r2, uvec2 bottom, uint user, uint mask, uint options)
{
    if (rowLayout == RAY_ROWS_METAL) {
        uint w = slot * 18u;
        rayRows[w + 0u] = floatBitsToUint(r0.x);
        rayRows[w + 1u] = floatBitsToUint(r1.x);
        rayRows[w + 2u] = floatBitsToUint(r2.x);
        rayRows[w + 3u] = floatBitsToUint(r0.y);
        rayRows[w + 4u] = floatBitsToUint(r1.y);
        rayRows[w + 5u] = floatBitsToUint(r2.y);
        rayRows[w + 6u] = floatBitsToUint(r0.z);
        rayRows[w + 7u] = floatBitsToUint(r1.z);
        rayRows[w + 8u] = floatBitsToUint(r2.z);
        rayRows[w + 9u] = floatBitsToUint(r0.w);
        rayRows[w + 10u] = floatBitsToUint(r1.w);
        rayRows[w + 11u] = floatBitsToUint(r2.w);
        rayRows[w + 12u] = options;
        rayRows[w + 13u] = mask;
        rayRows[w + 14u] = 0u;
        rayRows[w + 15u] = user;
        rayRows[w + 16u] = bottom.x;
        rayRows[w + 17u] = bottom.y;
        return;
    }

    uint w = slot * 16u;
    rayRows[w + 0u] = floatBitsToUint(r0.x);
    rayRows[w + 1u] = floatBitsToUint(r0.y);
    rayRows[w + 2u] = floatBitsToUint(r0.z);
    rayRows[w + 3u] = floatBitsToUint(r0.w);
    rayRows[w + 4u] = floatBitsToUint(r1.x);
    rayRows[w + 5u] = floatBitsToUint(r1.y);
    rayRows[w + 6u] = floatBitsToUint(r1.z);
    rayRows[w + 7u] = floatBitsToUint(r1.w);
    rayRows[w + 8u] = floatBitsToUint(r2.x);
    rayRows[w + 9u] = floatBitsToUint(r2.y);
    rayRows[w + 10u] = floatBitsToUint(r2.z);
    rayRows[w + 11u] = floatBitsToUint(r2.w);
    rayRows[w + 12u] = (user & 0xFFFFFFu) | (mask << 24u);
    rayRows[w + 13u] = (options & 0xFFu) << 24u;
    rayRows[w + 14u] = bottom.x;
    rayRows[w + 15u] = bottom.y;
}

// a row a Vulkan build reads but no trace may hit (the tail past the live count)
void ray_row_hide(uint slot)
{
    rayRows[slot * 16u + 12u] = 0u;
}

#endif
