/**
 * A building's enclosure volume (visu::graphics::Enclosure): which voxels are solid and how much
 * of the outdoor light reaches each probe between them. Sizes match enclosuregrid.eco.
 *
 * The includer declares `uint enclosure_word(uint i)` over the occupancy buffer first.
 */
#ifndef VISU_ENCLOSURE_GLSL
#define VISU_ENCLOSURE_GLSL

const ivec3 ENCLOSURE_VOXELS = ivec3(192, 80, 192);
const int ENCLOSURE_STEP = 4;
const ivec3 ENCLOSURE_PROBES = ENCLOSURE_VOXELS / ENCLOSURE_STEP;
// voxels under the building's floor datum: below it lies the ground
const int ENCLOSURE_GROUND = 4;
const uint ENCLOSURE_ROW_WORDS = 6u;
const uint ENCLOSURE_VALID = 1u;

bool enclosure_solid(ivec3 c, uint slot)
{
    if (any(lessThan(c, ivec3(0))) || any(greaterThanEqual(c, ENCLOSURE_VOXELS))) {
        return false;
    }
    uint row = (slot * uint(ENCLOSURE_VOXELS.z) + uint(c.z)) * uint(ENCLOSURE_VOXELS.y) + uint(c.y);
    uint word = enclosure_word(row * ENCLOSURE_ROW_WORDS + (uint(c.x) >> 5u));
    return ((word >> (uint(c.x) & 31u)) & 1u) != 0u;
}

uint enclosure_probe(ivec3 p, uint slot)
{
    ivec3 n = ENCLOSURE_PROBES;
    return ((slot * uint(n.z) + uint(p.z)) * uint(n.y) + uint(p.y)) * uint(n.x) + uint(p.x);
}

vec3 enclosure_probe_at(ivec3 p)
{
    return (vec3(p) + 0.5) * float(ENCLOSURE_STEP);
}

// whether nothing solid lies between two points less than a few probe steps apart
bool enclosure_clear(vec3 from, vec3 to, uint slot)
{
    vec3 d = to - from;
    ivec3 cell = ivec3(floor(from));
    ivec3 last = ivec3(floor(to));
    ivec3 dir = ivec3(sign(d));
    vec3 inv = 1.0 / max(abs(d), vec3(1e-5));
    vec3 next = mix(vec3(cell + 1) - from, from - vec3(cell), lessThan(d, vec3(0.0))) * inv;
    for (int i = 0; i < 24; i++) {
        if (enclosure_solid(cell, slot)) {
            return false;
        }
        if (cell == last || min(next.x, min(next.y, next.z)) > 1.0) {
            return true;
        }
        if (next.x <= next.y && next.x <= next.z) {
            cell.x += dir.x;
            next.x += inv.x;
        } else if (next.y <= next.z) {
            cell.y += dir.y;
            next.y += inv.y;
        } else {
            cell.z += dir.z;
            next.z += inv.z;
        }
    }
    return true;
}

#endif
