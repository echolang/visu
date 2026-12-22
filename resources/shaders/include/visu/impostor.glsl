/**
 * An impostor's atlas: N x N pictures of a model, each from one direction of the hemisphere above
 * it, laid out as an octahedron unfolded with +y up. A picture is the square of half side R round
 * the model's middle, seen without perspective; x runs along `right`, y along `up`. Mirrors
 * tools/blender/visu_io/impostor.py, which takes the pictures.
 */
#ifndef VISU_IMPOSTOR_GLSL
#define VISU_IMPOSTOR_GLSL

// -1..1 on the unfolded square to the direction it stands for
vec3 impostor_direction(vec2 e)
{
    float x = (e.x + e.y) * 0.5;
    float z = (e.x - e.y) * 0.5;
    return normalize(vec3(x, 1.0 - abs(x) - abs(z), z));
}

// the direction's place on the unfolded square, -1..1; one below the horizon takes the horizon
vec2 impostor_place(vec3 d)
{
    d.y = max(d.y, 0.0);
    vec2 p = d.xz / max(abs(d.x) + d.y + abs(d.z), 1e-6);
    return vec2(p.x + p.y, p.x - p.y);
}

// the picture's axes for the direction it was taken from
void impostor_axes(vec3 d, out vec3 right, out vec3 up)
{
    right = d.y > 0.9999 ? vec3(1.0, 0.0, 0.0) : normalize(vec3(d.z, 0.0, -d.x));
    up = cross(d, right);
}

// the three pictures round place `e` of an atlas of `n` a side, and how much each counts
void impostor_pictures(vec2 e, float n, out vec2 cell[3], out vec3 weight)
{
    vec2 g = clamp(e * 0.5 + 0.5, 0.0, 1.0) * (n - 1.0);
    vec2 base = min(floor(g), vec2(n - 2.0));
    vec2 f = g - base;
    bool wide = f.x > f.y;
    cell[0] = base;
    cell[1] = base + (wide ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
    cell[2] = base + vec2(1.0);
    weight = vec3(1.0 - max(f.x, f.y), abs(f.x - f.y), min(f.x, f.y));
}

#endif
