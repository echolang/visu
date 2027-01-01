/**
 * What a ray met: the place, the way it faces, the colour light finds there. Of a model the mean
 * colour of its material (visu::graphics::MaterialTones), of the ground what the land's colour map
 * says; no map of a material is read, as a diffuse ray stands for a wide cone.
 *
 * The includer includes visu/ray.glsl, defines RAY_GROUND_SLOT (the texture slot of the ground's
 * colours, `GroundGlow`) and hands `ground` its frame: xy the low corner, z one over its side in
 * metres, w 0 without a map.
 *
 * With RAY_DETAIL it also says which material was met and where on its maps, for a ray that stands for a
 * narrow cone (`ray_surface_look`).
 */
#ifndef VISU_RAY_SURFACE_GLSL
#define VISU_RAY_SURFACE_GLSL

layout(set = 1, binding = RAY_GROUND_SLOT) uniform sampler2D ray_ground_map;

#define RAY_LOOK_BOTH_SIDES 1u
#define RAY_LOOK_LEAF 2u

// earth and dry grass, for a land that showed no colours
const vec3 RAY_GROUND_PLAIN = vec3(0.13, 0.12, 0.07);

struct RaySurface {
    vec3 at;
    // metres along the ray, negative where it met nothing
    float t;
    // toward the side it was met from
    vec3 normal;
    // met from inside something solid
    bool inside;
    vec3 albedo;
    // light also comes through from behind
    bool leaf;
#ifdef RAY_DETAIL
    // the material's row, -1 for the ground
    int material;
    vec2 uv;
    // how much of the maps a metre of the surface takes
    float density;
#endif
};

vec3 ray_tone(uint bytes)
{
    vec3 c = unpackUnorm4x8(bytes).rgb;
    return c * c;
}

vec3 ray_word_vec3(uint word)
{
    return vec3(uintBitsToFloat(rayWords[word]), uintBitsToFloat(rayWords[word + 1u]), uintBitsToFloat(rayWords[word + 2u]));
}

vec3 ray_ground_normal(vec2 xz)
{
    vec2 p = ray_height_space(xz);
    ivec2 c = ivec2(floor(p));
    vec2 f = p - vec2(c);
    float a = ray_height_sample(c);
    float b = ray_height_sample(c + ivec2(1, 0));
    float d = ray_height_sample(c + ivec2(0, 1));
    float e = ray_height_sample(c + ivec2(1, 1));
    vec2 metres = rayHeight.map.xy / vec2(rayHeight.dims.xy);
    vec2 slope = vec2(mix(b - a, e - d, f.y), mix(d - a, e - b, f.x)) / metres;
    return normalize(vec3(-slope.x, 1.0, -slope.y));
}

vec3 ray_ground_albedo(vec2 xz, vec4 ground)
{
    if (ground.w <= 0.0) {
        return RAY_GROUND_PLAIN;
    }
    return textureLod(ray_ground_map, clamp((xz - ground.xy) * ground.z, vec2(0.0), vec2(1.0)), 0.0).rgb;
}

/**
 * The nearest surface along `dir` within `far` metres. `mask` and `cull` as in `ray_blocked`.
 * `groundFrom` is how near the ground counts: past its own cells for a ray that leaves it.
 */
RaySurface ray_surface(vec3 origin, vec3 dir, float far, float groundFrom, uint mask, uint cull, float spread, vec4 ground)
{
    RaySurface s;
    s.at = vec3(0.0);
    s.t = -1.0;
    s.normal = -dir;
    s.inside = false;
    s.albedo = vec3(0.0);
    s.leaf = false;
#ifdef RAY_DETAIL
    s.material = -1;
    s.uv = vec2(0.0);
    s.density = 0.0;
#endif

    g_raySpread = spread;
    rayQueryEXT q;
    rayQueryInitializeEXT(q, u_rayScene, cull, mask, origin, 0.001, dir, far);
    while (rayQueryProceedEXT(q)) {
        if (cull == 0u && rayQueryGetIntersectionTypeEXT(q, false) == gl_RayQueryCandidateIntersectionTriangleEXT && ray_candidate_blocks(q)) {
            rayQueryConfirmIntersectionEXT(q);
        }
    }

    bool met = rayQueryGetIntersectionTypeEXT(q, true) == gl_RayQueryCommittedIntersectionTriangleEXT;
    if (met) {
        s.t = rayQueryGetIntersectionTEXT(q, true);
    }

    float earth = ray_height_hit(origin, dir, groundFrom, met ? s.t : far);
    if (earth >= 0.0) {
        s.t = earth;
        s.at = origin + dir * earth;
        s.normal = ray_ground_normal(s.at.xz);
        s.inside = dot(s.normal, dir) > 0.0;
        s.albedo = ray_ground_albedo(s.at.xz, ground);
        return s;
    }
    if (!met) {
        return s;
    }

    uint bottom = rayQueryGetIntersectionInstanceCustomIndexEXT(q, true);
    uint geometry = rayQueryGetIntersectionGeometryIndexEXT(q, true);
    RayGeometry g = rayGeometries[rayBottoms[bottom].meta.z + geometry];
    uint stride = g.meta.w & RAY_GEOMETRY_STRIDE;
    uint first = g.meta.y + uint(rayQueryGetIntersectionPrimitiveIndexEXT(q, true)) * 3u;
    uint w0 = g.meta.z + rayIndices[first] * stride;
    vec3 p0 = ray_word_vec3(w0);
    vec3 e1 = ray_word_vec3(g.meta.z + rayIndices[first + 1u] * stride) - p0;
    vec3 e2 = ray_word_vec3(g.meta.z + rayIndices[first + 2u] * stride) - p0;
    mat3 turn = mat3(rayQueryGetIntersectionObjectToWorldEXT(q, true));
    vec3 across = cross(turn * e1, turn * e2);
    // which side is out is what the vertices say, not the order of the corners, and a mirrored
    // copy turns it round
    float outward = sign(dot(cross(e1, e2), ray_word_vec3(w0 + SCENE_WORD_NORMAL))) * sign(determinant(turn));
    float size = length(across);
    // a sliver has no side of its own
    vec3 n = size > 1e-12 ? across / size * (outward == 0.0 ? 1.0 : outward) : -dir;
    bool behind = dot(n, dir) > 0.0;
    s.at = origin + dir * s.t;
    s.normal = behind ? -n : n;
    // a crown is no closed body, whatever its far shell looks like
    s.inside = behind && (g.tone.y & (RAY_LOOK_BOTH_SIDES | RAY_LOOK_LEAF)) == 0u;
    s.albedo = ray_tone(g.tone.x);
    s.leaf = (g.tone.y & RAY_LOOK_LEAF) != 0u;
#ifdef RAY_DETAIL
    vec2 b = rayQueryGetIntersectionBarycentricsEXT(q, true);
    vec2 uv0 = ray_word_uv(w0);
    vec2 d1 = ray_word_uv(g.meta.z + rayIndices[first + 1u] * stride) - uv0;
    vec2 d2 = ray_word_uv(g.meta.z + rayIndices[first + 2u] * stride) - uv0;
    s.material = int(g.meta.x);
    s.uv = uv0 + d1 * b.x + d2 * b.y;
    s.density = sqrt(abs(d1.x * d2.y - d1.y * d2.x) / max(size, 1e-12));
#endif
    return s;
}

#ifdef RAY_DETAIL
// the colour of what `s` met from its own maps, `wide` metres of it averaged, and in `glow` the light
// it gives off itself, `dusk` 1 while the lamps are lit that burn from dusk on
vec3 ray_surface_look(RaySurface s, float wide, float dusk, out vec3 glow)
{
    glow = vec3(0.0);
    if (s.material < 0) {
        return s.albedo;
    }
    ModelMaterial mat = materials[s.material];
    vec2 uv = s.uv * mat.uv_scale.xy;
    float across = wide * s.density * max(mat.uv_scale.x, mat.uv_scale.y);
    int flags = int(mat.factors.z + 0.5);
    if (dot(mat.emissive.rgb, vec3(1.0)) * ((flags & MODEL_DUSK_EMISSION) != 0 ? dusk : 1.0) > 0.0) {
        vec2 size = table_size(mat.maps1.z);
        glow = mat.emissive.rgb * table_sample_lod(mat.maps1.z, MODEL_TABLE_SAMPLER, uv, log2(max(across * size.x, 1.0))).rgb;
    }
    if ((flags & MODEL_MAP_ALBEDO) == 0) {
        return s.albedo;
    }
    vec2 size = table_size(mat.maps0.x);
    return table_sample_lod(mat.maps0.x, MODEL_TABLE_SAMPLER, uv, log2(max(across * size.x, 1.0))).rgb;
}
#endif

#endif
