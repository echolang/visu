/**
 * The light that arrives round points in the air (visu::graphics::ProbeCascades): GI_CASCADES boxes
 * of probes round the eye, each twice as wide apart as the last. A probe holds the light from every
 * side as an octahedron and, to know what it can see, how far it is to what stands there. Probes
 * stay put in the world: a box moves by whole cells and the cells that come in take the places of
 * those that go out.
 *
 * Light is what the light pass multiplies by an albedo, as everywhere in visu/gi_world.glsl, which
 * declares `gi_cascades`. After Majercik et al. 2019, "Dynamic Diffuse Global Illumination with
 * Ray-Traced Irradiance Fields", and 2021, "Scaling Probe-Based Real-Time Dynamic Global
 * Illumination for Production".
 */
#ifndef VISU_GI_PROBE_GLSL
#define VISU_GI_PROBE_GLSL

const ivec3 GI_CELLS = ivec3(20, 10, 20);
#define GI_CASCADES 6
#define GI_CELLS_ALL 4000
// texels a side of a probe's light and of its distances, the border not counted
#define GI_LIGHT_SIDE 6
#define GI_DEPTH_SIDE 14

// xyz where it stands from the middle of its cell in metres, w the updates it had, 0 for none and
// below for one in a wall or in the ground
layout(std430, set = 2, binding = 9)
#ifndef GI_PROBES_WRITE
readonly
#endif
buffer GiProbeBuffer {
    vec4 gi_probe_rows[];
};

#ifndef GI_PROBES_WRITE
layout(set = 1, binding = 9) uniform sampler2D gi_probe_lights;
layout(set = 1, binding = 10) uniform sampler2D gi_probe_depths;
#endif

vec2 gi_oct(vec3 d)
{
    vec2 p = d.xy / (abs(d.x) + abs(d.y) + abs(d.z));
    if (d.z < 0.0) {
        p = (1.0 - abs(p.yx)) * vec2(p.x >= 0.0 ? 1.0 : -1.0, p.y >= 0.0 ? 1.0 : -1.0);
    }
    return p;
}

vec3 gi_unoct(vec2 p)
{
    vec3 d = vec3(p, 1.0 - abs(p.x) - abs(p.y));
    if (d.z < 0.0) {
        d.xy = (1.0 - abs(d.yx)) * vec2(d.x >= 0.0 ? 1.0 : -1.0, d.y >= 0.0 ? 1.0 : -1.0);
    }
    return normalize(d);
}

ivec3 gi_wrap(ivec3 cell)
{
    return ((cell % GI_CELLS) + GI_CELLS) % GI_CELLS;
}

int gi_probe_row(int cascade, ivec3 wrapped)
{
    return cascade * GI_CELLS_ALL + (wrapped.y * GI_CELLS.z + wrapped.z) * GI_CELLS.x + wrapped.x;
}

// the low texel of probe `row`'s square of `side` texels, border included
ivec2 gi_probe_texel(int row, int side)
{
    int cascade = row / GI_CELLS_ALL;
    int at = row % GI_CELLS_ALL;
    int across = GI_CELLS.x * GI_CELLS.z;
    return ivec2(at % across, cascade * GI_CELLS.y + at / across) * side;
}

vec2 gi_probe_uv(int row, vec2 oct, int inner)
{
    vec2 size = vec2(GI_CELLS.x * GI_CELLS.z, GI_CASCADES * GI_CELLS.y) * float(inner + 2);
    return (vec2(gi_probe_texel(row, inner + 2)) + 1.0 + (oct * 0.5 + 0.5) * float(inner)) / size;
}

// the cell probe `row` stands for now
ivec3 gi_probe_cell(int row, vec4 box)
{
    int at = row % GI_CELLS_ALL;
    ivec3 wrapped = ivec3(at % GI_CELLS.x, at / (GI_CELLS.x * GI_CELLS.z), (at / GI_CELLS.x) % GI_CELLS.z);
    ivec3 low = ivec3(box.xyz);
    return low + gi_wrap(wrapped - low);
}

#ifndef GI_PROBES_WRITE
// the light on a surface at `at` that faces `n`, from the eight probes of one cascade round it; a
// how much they have to say, 0 for nothing
vec4 gi_probe_box(int cascade, vec3 at, vec3 n, vec3 toEye)
{
    vec4 box = gi_cascades[cascade];
    float apart = box.w;
    // off the surface, toward where one looks from: right on it a probe's distances cannot tell
    // the surface from what lies behind it
    vec3 from = at + (n * 0.6 + toEye * 0.4) * min(0.25 * apart, 0.75);
    vec3 g = from / apart - 0.5;
    ivec3 base = ivec3(floor(g));
    vec3 f = g - vec3(base);
    vec4 sum = vec4(0.0);
    for (int i = 0; i < 8; i++) {
        ivec3 o = ivec3(i & 1, (i >> 1) & 1, i >> 2);
        ivec3 cell = base + o;
        int row = gi_probe_row(cascade, gi_wrap(cell));
        vec4 probe = gi_probe_rows[row];
        if (probe.w <= 0.0) {
            continue;
        }
        vec3 p = (vec3(cell) + 0.5) * apart + probe.xyz;
        vec3 near = mix(1.0 - f, f, vec3(o));
        float w = near.x * near.y * near.z + 1e-4;
        // one behind the surface is mostly in another room: asked only where there is no other
        float ahead = dot(normalize(p - at), n);
        w *= ahead > 0.0 ? 0.25 + 0.75 * ahead : 0.25 * pow(1.0 + ahead, 4.0);
        // whether it can see the place
        vec3 way = from - p;
        float dist = length(way);
        vec2 seen = textureLod(gi_probe_depths, gi_probe_uv(row, gi_oct(way / max(dist, 1e-4)), GI_DEPTH_SIDE), 0.0).rg;
        if (dist > seen.x) {
            float spread = abs(seen.x * seen.x - seen.y);
            float over = dist - seen.x;
            float chance = spread / (spread + over * over);
            w *= chance * chance * chance;
        }
        // little weights count for less still, or they add up to a leak
        w *= w < 0.2 ? w * w * 25.0 : 1.0;
        // and one that sees nothing of the place still speaks where all others are as blind
        w = max(w, 1e-7);
        sum += vec4(textureLod(gi_probe_lights, gi_probe_uv(row, gi_oct(n), GI_LIGHT_SIDE), 0.0).rgb, 1.0) * w;
    }
    return sum.a > 0.0 ? vec4(sum.rgb / sum.a, sum.a) : vec4(0.0);
}

// how far inside a cascade's box `at` lies, 1 from a cell and a half in on
float gi_probe_inside(int cascade, vec3 at)
{
    vec4 box = gi_cascades[cascade];
    vec3 g = at / box.w - box.xyz;
    vec3 rim = min(g, vec3(GI_CELLS) - g);
    return clamp(min(rim.x, min(rim.y, rim.z)) - 1.0, 0.0, 1.0);
}

// the light on a surface at `at` that faces `n`, from the finest cascade that reaches it, going over
// into the next toward its rim; a 0 where none knows the place. `strict`: a finer cascade that
// does not know it yet, or is blind there, says black and no wider one is asked. A wide one misses
// a whole house with its rays and takes a room for open country
vec4 gi_probe_light(vec3 at, vec3 n, vec3 toEye, bool strict)
{
    vec3 light = vec3(0.0);
    float left = 1.0;
    for (int c = 0; c < GI_CASCADES && left > 0.01; c++) {
        float share = gi_probe_inside(c, at) * left;
        if (share <= 0.0) {
            continue;
        }
        vec4 found = gi_probe_box(c, at, n, toEye);
        if (found.a <= (strict ? 1e-4 : 0.0)) {
            left -= strict ? share : 0.0;
            continue;
        }
        light += found.rgb * share;
        left -= share;
    }
    return left < 0.99 ? vec4(light / (1.0 - left), 1.0 - left) : vec4(0.0);
}
#endif

#endif
