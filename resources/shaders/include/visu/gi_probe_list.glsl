/**
 * Which probes this frame updates and where their rays go, for the two kernels that do it
 * (visu::graphics::GiProbePass). Behind visu/gi_world.glsl or visu/gi_probe.glsl.
 */
#ifndef VISU_GI_PROBE_LIST_GLSL
#define VISU_GI_PROBE_LIST_GLSL

#define GI_PROBE_RAYS 64u
// a probe's rays, then where it stands (xyz) and whether it was traced at all (w)
#define GI_PROBE_STRIDE 65u
// it came in with this frame's move: what its place held is of somewhere else
#define GI_ENTRY_FRESH 0x80000000u
#define GI_PROBE_LIST 512

layout(std140, set = 0, binding = 2) uniform ProbeList {
    // x how many, y the frame
    uvec4 u_probes;
    // x the least share of a new update once a probe has settled, y the brightest a ray may be
    vec4 u_settle;
    // a probe's row and GI_ENTRY_FRESH, four a row
    uvec4 u_list[GI_PROBE_LIST];
};

uint probe_entry(uint slot)
{
    return u_list[slot >> 2][slot & 3u];
}

// ray `i` of a probe: evenly round, turned anew every frame
vec3 probe_way(uint i, uint row)
{
    float y = 1.0 - (2.0 * float(i) + 1.0) / float(GI_PROBE_RAYS);
    float phi = 2.399963 * float(i);
    float r = sqrt(max(1.0 - y * y, 0.0));
    vec3 d = vec3(cos(phi) * r, y, sin(phi) * r);
    // a turn from three random numbers (Shoemake)
    uvec3 v = uvec3(row, u_probes.y, 77u) * 1664525u + 1013904223u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    vec3 u = vec3(v >> 8u) / 16777216.0;
    vec4 q = vec4(
        sqrt(1.0 - u.x) * sin(6.2831853 * u.y),
        sqrt(1.0 - u.x) * cos(6.2831853 * u.y),
        sqrt(u.x) * sin(6.2831853 * u.z),
        sqrt(u.x) * cos(6.2831853 * u.z)
    );
    return d + 2.0 * cross(q.xyz, cross(q.xyz, d) + q.w * d);
}

#endif
