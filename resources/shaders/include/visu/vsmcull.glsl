/**
 * The uniform and the state words the shadow atlas kernels share. Mirrors
 * visu::graphics::VsmParams and the VSM_STATE_* layout of ShadowAtlas.
 */
#ifndef VISU_VSMCULL_GLSL
#define VISU_VSMCULL_GLSL

#include "visu/vsm.glsl"
#include "visu/light_gpu.glsl"

layout(std140, set = 0, binding = 0) uniform VsmParams {
    mat4 u_vsm_view;
    // xyz play eye, w projection scale along y
    vec4 u_vsm_eye;
    // x width, y height, z mip bias, w receiver step in pixels
    vec4 u_vsm_screen;
    vec4 u_vsm_cluster_head;
    vec4 u_vsm_cluster_z;
    // x light rows, y frame, z most dirty pages, w changed boxes
    uvec4 u_vsm_counts;
    // x shadow distance: lights farther from the eye light without a shadow; y lights changed
    // this frame; z levels coarser a light that moved this frame asks for,
    // w 1 while only people read pages
    vec4 u_vsm_shadow;
};

// state: the clear draw, misses per mip, candidates per list, dirty pages, misses dropped
#define VSM_STATE_CLEAR 0u
#define VSM_STATE_MISSES 4u
#define VSM_STATE_CANDIDATES 9u
#define VSM_STATE_DIRTY 12u
#define VSM_STATE_DROPPED 13u
// the pool's own level bias, fixed point 1/256: raised while misses outrun free pages
#define VSM_STATE_BIAS 14u
// the lights with changed pages take turns, one in this many a frame: a light's pages are redrawn
// together or not at all, or a walking shadow tears along its pages. Carried like the bias
#define VSM_STATE_TURNS 15u
// the copy dispatch: one workgroup per dirty page
#define VSM_STATE_COPY 16u
// the draws the requested pages want that a caster changed; of the lights whose turn it is the pages
// that take one draw (VSM_STATE_LISTED) and those that take two (VSM_STATE_PAIRED)
#define VSM_STATE_CHANGED 19u
#define VSM_STATE_LISTED 20u
// most pages a frame draws, 0 for all it may: quartered when the scene could not hold what they
// show, doubled again when it could. Carried like the bias
#define VSM_STATE_LIMIT 21u
#define VSM_STATE_PAIRED 22u
#define VSM_STATE_WORDS 24u
// levels from this one on are coarse: their texels are wider than what the eye sees of a caster
#define VSM_COARSE_FROM 2u
// points a screen of 2560 has in a metre a metre off
#define VSM_SCREEN_DOTS 2009.0
// pages the limit never goes under
#define VSM_LIMIT_LEAST 8u

#define VSM_MISS_MAX 16384u
// the changed pages that take one draw, after the misses of every mip, and those that take two
#define VSM_CHANGED_LIST (VSM_MIPS * VSM_MISS_MAX)
#define VSM_PAIRED_LIST (VSM_CHANGED_LIST + VSM_MISS_MAX / 2u)

// what a physical page's owner word says beside the page's key. LAYERED: the depths of what rests
// are kept by themselves, so when a mover changed it only what moves is drawn over them.
// STALE: something that rests came, went or changed, so all of it has to be drawn again
#define VSM_OWNER_KEY 0x3FFFFFFFu
#define VSM_OWNER_LAYERED 0x40000000u
#define VSM_OWNER_STALE 0x80000000u

// what a dirty page's draw holds, and so what the copy makes of it: all its casters; what moves, over
// the kept depths of what rests; what rests, to keep; what moves, over the draw before this one
#define VSM_DRAW_ALL 0u
#define VSM_DRAW_MOVING 1u
#define VSM_DRAW_RESTING 2u
#define VSM_DRAW_OVER 3u

#define VSM_TURNS_MAX 8u

// a page unused this long is taken before one used just now. Two rounds of the camera's jitter: what
// only some of its positions ask for is not thrown out between them
#define VSM_STALE_FRAMES 16u

#endif
