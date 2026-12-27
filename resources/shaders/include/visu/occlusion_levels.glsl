/**
 * The farthest-depth pyramid in one texture (visu::graphics::Occlusion): level 0 on the left, a
 * texel for every 2 x 2 of the occluders' depth, the coarser ones stacked on its right. A level's
 * size rounds up, so a texel of it covers every child.
 */
#ifndef VISU_OCCLUSION_LEVELS_GLSL
#define VISU_OCCLUSION_LEVELS_GLSL

// levels one workgroup of the first kernel makes, and the most there are
#define OCCLUSION_GROUP_LEVELS 5
#define OCCLUSION_LEVELS_MAX 12

// `depth` is the size of the occluders' depth
ivec2 occlusion_level_size(ivec2 depth, int level)
{
    return (depth + (1 << (level + 1)) - 1) >> (level + 1);
}

ivec2 occlusion_level_at(ivec2 depth, int level)
{
    if (level == 0) {
        return ivec2(0);
    }

    ivec2 at = ivec2(occlusion_level_size(depth, 0).x, 0);
    for (int i = 1; i < level; i++) {
        at.y += occlusion_level_size(depth, i).y;
    }
    return at;
}

#endif
