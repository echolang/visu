/**
 * The frame's joint palette, storage slot 9 (visu::graphics::SKIN_PALETTE_SLOT), and the
 * four-influence blend. Each joint is three rows: the rows of the top 3x4 of its
 * column-major skinning matrix. An instance's joints start at its palette base row.
 */
#ifndef VISU_SKIN_GLSL
#define VISU_SKIN_GLSL

layout(std430, set = 2, binding = 9) readonly buffer SkinPalette {
    vec4 u_skin_rows[];
};

// blend the rows first, then build one matrix: 12 madds per influence instead of 16
mat4 skin_matrix(uvec4 joints, vec4 weights, float base)
{
    uint b = uint(base + 0.5);
    uvec4 at = uvec4(b) + joints * 3u;
    vec4 r0 = u_skin_rows[at.x] * weights.x
        + u_skin_rows[at.y] * weights.y
        + u_skin_rows[at.z] * weights.z
        + u_skin_rows[at.w] * weights.w;
    vec4 r1 = u_skin_rows[at.x + 1u] * weights.x
        + u_skin_rows[at.y + 1u] * weights.y
        + u_skin_rows[at.z + 1u] * weights.z
        + u_skin_rows[at.w + 1u] * weights.w;
    vec4 r2 = u_skin_rows[at.x + 2u] * weights.x
        + u_skin_rows[at.y + 2u] * weights.y
        + u_skin_rows[at.z + 2u] * weights.z
        + u_skin_rows[at.w + 2u] * weights.w;
    return mat4(
        vec4(r0.x, r1.x, r2.x, 0.0),
        vec4(r0.y, r1.y, r2.y, 0.0),
        vec4(r0.z, r1.z, r2.z, 0.0),
        vec4(r0.w, r1.w, r2.w, 1.0)
    );
}

// a joint's share changes by this much a metre at most, as the ten bits of a change hold it
const float SKIN_CHANGE_MOST = 48.0;

// how much farther a step along the cloth goes because the joints' shares change on the way: `change`
// holds the second, third and fourth joint's, a metre along, and the first gets what they lose.
// Measured from the first joint, so what the ten bits round off is not carried through the world
vec3 skin_change(uvec4 joints, uint change, vec3 position, float base, mat3 world)
{
    vec3 share = vec3(bitfieldExtract(int(change), 0, 10), bitfieldExtract(int(change), 10, 10), bitfieldExtract(int(change), 20, 10)) * (SKIN_CHANGE_MOST / 511.0);
    uvec4 at = uvec4(uint(base + 0.5)) + joints * 3u;
    vec4 r0 = u_skin_rows[at.y] * share.x + u_skin_rows[at.z] * share.y + u_skin_rows[at.w] * share.z
        - u_skin_rows[at.x] * (share.x + share.y + share.z);
    vec4 r1 = u_skin_rows[at.y + 1u] * share.x + u_skin_rows[at.z + 1u] * share.y + u_skin_rows[at.w + 1u] * share.z
        - u_skin_rows[at.x + 1u] * (share.x + share.y + share.z);
    vec4 r2 = u_skin_rows[at.y + 2u] * share.x + u_skin_rows[at.z + 2u] * share.y + u_skin_rows[at.w + 2u] * share.z
        - u_skin_rows[at.x + 2u] * (share.x + share.y + share.z);
    vec4 p = vec4(position, 1.0);
    return world * vec3(dot(r0, p), dot(r1, p), dot(r2, p));
}

#endif
