/**
 * What a cull set counts (`SceneCullSet.counters`), for its own stages and for whoever asks afterwards.
 * Mirrors the SCENE_COUNTER_* constants of visu::graphics::GpuScene.
 */
#ifndef VISU_SCENECULL_COUNTERS_GLSL
#define VISU_SCENECULL_COUNTERS_GLSL

// counters: the stage totals as kept, what each stage dropped, then one count per view
#define SCENE_COUNTER_CHUNK_PAIRS 0u
#define SCENE_COUNTER_PAIRS 1u
#define SCENE_COUNTER_ITEMS 2u
#define SCENE_COUNTER_TRIANGLES 3u
#define SCENE_COUNTER_DROPPED_CHUNK_PAIRS 4u
#define SCENE_COUNTER_DROPPED_PAIRS 5u
#define SCENE_COUNTER_DROPPED_ITEMS 6u
#define SCENE_COUNTER_DROPPED_TRIANGLES 7u
#define SCENE_COUNTER_VIEW_BASE 8u
#define SCENE_VIEWS_MAX 256u
// each pass's first chunk pair, then the total, past the views (scene_args step 0)
#define SCENE_COUNTER_PASS_BASE (SCENE_COUNTER_VIEW_BASE + SCENE_VIEWS_MAX + 1u)
// the lengths the matrix and the pair count scans run over, written on the GPU
#define SCENE_COUNTER_MATRIX_SCAN (SCENE_COUNTER_PASS_BASE + 6u)
#define SCENE_COUNTER_PAIR_SCAN (SCENE_COUNTER_MATRIX_SCAN + 1u)
// the meshlets the meshlet stage walks (every kept pair's, flattened) and the length of the
// per-workgroup count scans that follow
#define SCENE_COUNTER_WALK (SCENE_COUNTER_PAIR_SCAN + 1u)
#define SCENE_COUNTER_WALK_SCAN (SCENE_COUNTER_WALK + 1u)
// meshlets a set may walk per item it holds (GpuScene SCENE_WALK_PER_ITEM)
#define SCENE_WALK_PER_ITEM 2u

#endif
