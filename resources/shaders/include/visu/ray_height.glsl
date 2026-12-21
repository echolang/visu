/**
 * Tracing visu::graphics::RayHeightfield: a terrain as a heightfield, never as triangles. Its
 * exact surface is the terrain's own height texture (a slot of the bound texture table, filtered
 * the way the terrain samples it: sample i of a row sits at texel coordinate i). Above it a max
 * pyramid in one storage buffer (set 2, binding 11): a level-0 node is the highest sample of 2 x 2
 * cells, each level above the highest of 2 x 2 nodes below, to one node.
 *
 * `ray_height_hit` is the max-mip march (Tevs et al. 2008, Dick et al. 2009): from the top level a
 * node the ray stays above over its whole span is skipped, a node it may dip into is opened, and
 * at level 0 each cell's bilinear patch is tested at the ray's entry, middle and exit. A ray
 * rising past the highest sample is done. World heights throughout: the nodes hold the terrain's
 * height plus its origin.
 *
 * The includer includes visu/bindless.glsl (and enables GL_EXT_nonuniform_qualifier); a frame with
 * no heightfield binds a header with zero levels, which every query answers as a miss.
 */
#ifndef VISU_RAY_HEIGHT_GLSL
#define VISU_RAY_HEIGHT_GLSL

// most nodes and cells one query visits
#ifndef RAY_HEIGHT_STEPS
#define RAY_HEIGHT_STEPS 160
#endif

// RayHeightHeaderGpu
struct RayHeightHeader {
    // x, y samples a row and a column, z levels (0: none), w the height texture's table slot
    uvec4 dims;
    // x, y the terrain's size in metres, z, w its offset: uv = (xz - origin.xz + offset) / size
    vec4 map;
    // xyz the terrain's origin (its translation), w the highest sample in world metres
    vec4 origin;
    // node offset of each level into the node array, four a row
    uvec4 offsets[4];
    // nodes of each level, x | z << 16, four a row
    uvec4 sizes[4];
};

layout(std430, set = 2, binding = 11) buffer RayHeight {
    RayHeightHeader rayHeight;
    float rayHeightNodes[];
};

uint ray_height_offset(uint level)
{
    return rayHeight.offsets[level >> 2][level & 3u];
}

uvec2 ray_height_size(uint level)
{
    uint s = rayHeight.sizes[level >> 2][level & 3u];
    return uvec2(s & 0xFFFFu, s >> 16);
}

float ray_height_node(uint level, uvec2 n)
{
    return rayHeightNodes[ray_height_offset(level) + n.y * ray_height_size(level).x + n.x];
}

// sample `p` (clamped to the grid) in world metres
float ray_height_sample(ivec2 p)
{
    ivec2 last = ivec2(rayHeight.dims.xy) - 1;
    return table_fetch(rayHeight.dims.w, clamp(p, ivec2(0), last), 0).r + rayHeight.origin.y;
}

// metres between two samples (the larger axis): a shadow ray from the terrain starts past its own
// cells, which the drawn surface (tessellated coarser far away) may dip under
float ray_height_cell()
{
    vec2 cells = max(vec2(rayHeight.dims.xy) - 1.0, vec2(1.0));
    return max(rayHeight.map.x / cells.x, rayHeight.map.y / cells.y);
}

// world xz to sample space, where sample i sits at i
vec2 ray_height_space(vec2 xz)
{
    vec2 scale = vec2(rayHeight.dims.xy) / rayHeight.map.xy;
    return (xz - rayHeight.origin.xz + rayHeight.map.zw) * scale - 0.5;
}

// a cell's bilinear surface at `f` (0..1 inside it), from its corners (x0z0, x1z0, x0z1, x1z1)
float ray_height_patch(vec4 h, vec2 f)
{
    f = clamp(f, vec2(0.0), vec2(1.0));
    return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
}

// a step along the ray that crosses a thousandth of a node `span` cells wide: picks the node ahead
// of a boundary and keeps t moving, where a fixed nudge in sample space would drown in float32 past
// a few thousand samples
float ray_height_eps(float span, vec2 d)
{
    return 1e-3 * span / max(max(abs(d.x), abs(d.y)), 1e-12);
}

// the first t in [ta, tb] at which the ray (sample space o + d t, height oy + dy t) dips under
// the cells it crosses, at most the four of one level-0 node, or -1
float ray_height_cells(vec2 o, vec2 d, vec2 inv, float oy, float dy, float ta, float tb)
{
    float t = ta;
    float eps = ray_height_eps(1.0, d);
    for (int k = 0; k < 4 && t < tb; k++) {
        vec2 p = o + d * t;
        vec2 c = floor(o + d * (t + eps));
        vec2 te = (c + step(vec2(0.0), d) - o) * inv;
        float tc = min(min(te.x, te.y), tb);
        ivec2 ci = ivec2(c);
        vec4 h = vec4(
            ray_height_sample(ci),
            ray_height_sample(ci + ivec2(1, 0)),
            ray_height_sample(ci + ivec2(0, 1)),
            ray_height_sample(ci + ivec2(1, 1))
        );
        float tm = (t + tc) * 0.5;
        if (oy + dy * t < ray_height_patch(h, p - c)) {
            return t;
        }
        if (oy + dy * tm < ray_height_patch(h, o + d * tm - c)) {
            return tm;
        }
        if (oy + dy * tc < ray_height_patch(h, o + d * tc - c)) {
            return tc;
        }
        t = max(tc, t + eps);
    }
    return -1.0;
}

/**
 * The distance along `dir` (normalised) from `origin` to the first point in [tmin, tmax] under
 * the terrain, or -1: outside the grid the terrain is not there.
 */
float ray_height_hit(vec3 origin, vec3 dir, float tmin, float tmax)
{
    uint levels = rayHeight.dims.z;
    if (levels == 0u) {
        return -1.0;
    }

    vec2 o = ray_height_space(origin.xz);
    vec2 d = dir.xz * (vec2(rayHeight.dims.xy) / rayHeight.map.xy);
    vec2 inv = vec2(
        abs(d.x) > 1e-12 ? 1.0 / d.x : 1e30,
        abs(d.y) > 1e-12 ? 1.0 / d.y : 1e30
    );

    // clip to the grid, and to below the highest sample
    vec2 hi = vec2(rayHeight.dims.xy) - 1.0;
    vec2 t0 = (vec2(0.0) - o) * inv;
    vec2 t1 = (hi - o) * inv;
    vec2 tn = min(t0, t1);
    vec2 tf = max(t0, t1);
    float ta = max(tmin, max(tn.x, tn.y));
    float tb = min(tmax, min(tf.x, tf.y));
    float top = rayHeight.origin.w;
    if (dir.y > 0.0) {
        tb = min(tb, (top - origin.y) / dir.y);
    } else if (origin.y + dir.y * ta > top) {
        if (dir.y >= 0.0) {
            return -1.0;
        }
        ta = max(ta, (top - origin.y) / dir.y);
    }
    if (ta >= tb) {
        return -1.0;
    }

    uint level = levels - 1u;
    float t = ta;
    for (int i = 0; i < RAY_HEIGHT_STEPS && t < tb; i++) {
        float span = float(2u << level);
        float eps = ray_height_eps(span, d);
        vec2 cell = floor((o + d * (t + eps)) / span);
        vec2 lo = cell * span;
        vec2 te = (lo + step(vec2(0.0), d) * span - o) * inv;
        float exit = min(min(te.x, te.y), tb);
        float y0 = origin.y + dir.y * t;
        float y1 = origin.y + dir.y * exit;
        uvec2 n = uvec2(clamp(cell, vec2(0.0), vec2(ray_height_size(level)) - 1.0));
        if (min(y0, y1) > ray_height_node(level, n)) {
            // skip the node; climb when the step left its parent too
            float next = max(exit, t + eps);
            vec2 after = o + d * (next + eps);
            if (level + 1u < levels && floor(after / (span * 2.0)) != floor(cell * 0.5)) {
                level = level + 1u;
            }
            t = next;
            continue;
        }
        if (level > 0u) {
            level = level - 1u;
            continue;
        }

        float hit = ray_height_cells(o, d, inv, origin.y, dir.y, t, exit);
        if (hit >= 0.0) {
            return hit;
        }
        t = max(exit, t + ray_height_eps(1.0, d));
        if (levels > 1u) {
            level = 1u;
        }
    }
    return -1.0;
}

#endif
