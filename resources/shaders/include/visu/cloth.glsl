/**
 * What a person's cloth is woven or printed with. The includer includes visu/bindless.glsl,
 * visu/material_table.glsl and visu/people_surface.glsl. A cloth's row keeps its pattern where
 * other materials have a glow, a crop and a height (`ModelBank.peopleRow`).
 */
#ifndef VISU_CLOTH_GLSL
#define VISU_CLOTH_GLSL

// the dye at map uv `uv`: `dye` where the pattern leaves the cloth alone
vec3 cloth_pattern(ModelMaterial mat, vec2 uv, vec3 dye)
{
    vec3 p = table_sample(mat.maps1.z, MODEL_TABLE_SAMPLER, uv * mat.surface.x).rgb;
    dye = mix(dye, mat.emissive.rgb, p.r);
    dye = mix(dye, people_paint(mat.maps1.w).rgb * 2.0, p.g);
    return dye * (p.b * 2.0);
}

// metres a tile of folds covers, how much shorter cloth gets before it folds, and where the folds
// are at their deepest
const float FOLD_METRES = 0.48;
const vec2 FOLD_FROM = vec2(0.03, 0.30);

// how long a step along the cloth's u and v is at a place that changes by `px` and `py` over a pixel
void cloth_axes(vec3 px, vec3 py, vec2 cx, vec2 cy, out vec3 along_u, out vec3 along_v)
{
    along_u = px * cy.y - py * cx.y;
    along_v = py * cx.x - px * cy.x;
}

// `n` with the folds of the cloth at `at`, which lies at `rest` when nobody moves: what a pose pushes
// together along a line folds across it. How far is read off the triangle, now against at rest
vec3 cloth_folds(ModelMaterial mat, vec2 uv, vec3 at, vec3 rest, vec3 n)
{
    vec2 c = uv * mat.uv_scale.z;
    vec2 cx = dFdx(c);
    vec2 cy = dFdy(c);
    float area = cx.x * cy.y - cx.y * cy.x;
    if (abs(area) < 1e-14) {
        return n;
    }

    vec3 u;
    vec3 v;
    vec3 rest_u;
    vec3 rest_v;
    cloth_axes(dFdx(at), dFdy(at), cx, cy, u, v);
    cloth_axes(dFdx(rest), dFdy(rest), cx, cy, rest_u, rest_v);
    vec4 now = vec4(length(u), length(u + v), length(v), length(v - u));
    vec4 before = vec4(length(rest_u), length(rest_u + rest_v), length(rest_v), length(rest_v - rest_u));
    vec4 deep = smoothstep(vec4(FOLD_FROM.x), vec4(FOLD_FROM.y), 1.0 - now / max(before, vec4(1e-12))) * mat.factors.w;
    vec4 slope = (table_sample(mat.maps1.y, MODEL_TABLE_SAMPLER, c / FOLD_METRES) * 2.0 - 1.0) * deep;
    slope *= sign(area) / max(now, vec4(1e-12));
    return normalize(n - u * slope.x - (u + v) * slope.y - v * slope.z - (v - u) * slope.w);
}

// metres the stitch map tells about on either side of a row, stitches in one turn of its phase, half
// a thread's width, how wide it pulls the cloth in, and about how long a stitch is
const float STITCH_REACH = 0.006;
const float STITCH_COUNT = 4.0;
const float STITCH_THREAD = 0.00032;
const float STITCH_GROOVE = 0.0013;
const float STITCH_LONG = 0.0022;

// rows of stitches over the cloth at `at`. The map holds no threads but where they are: red how far
// off the row's middle, green and blue the turn along it, alpha half the way between the two rows
// of a double one. So a thread is sharp however near one looks. `thread` in maps0.z, alpha 0 takes the cloth's dye
void cloth_stitches(ModelMaterial mat, vec2 uv, vec3 at, inout vec3 n, inout vec3 albedo)
{
    vec4 s = table_sample(mat.maps0.w, MODEL_TABLE_SAMPLER, uv);
    vec3 px = dFdx(at);
    vec3 py = dFdy(at);
    float away = (s.r * 2.0 - 1.0) * STITCH_REACH;
    vec2 change = vec2(dFdx(away), dFdy(away));
    vec2 turn = s.gb * 2.0 - 1.0;
    float live = smoothstep(0.25, 0.6, length(turn));
    if (live <= 0.0) {
        return;
    }

    float side = away < 0.0 ? -1.0 : 1.0;
    float off = abs(away) - s.a * STITCH_REACH;
    float pixel = max(length(px), length(py));
    float seen = min(1.0, 2.0 * STITCH_THREAD / pixel);
    float across = clamp((STITCH_THREAD - abs(off)) / pixel + 0.5, 0.0, 1.0);
    float step_ = fract(atan(turn.y, turn.x) / 6.2831853 * STITCH_COUNT);
    float soft = clamp(pixel / STITCH_LONG, 0.04, 0.5);
    float along = 1.0 - smoothstep(0.40 - soft, 0.40 + soft, abs(step_ - 0.5));
    along = mix(along, 0.8, smoothstep(0.3, 0.8, pixel / STITCH_LONG));
    float cover = across * along * seen * live;
    float groove = exp(-(off * off) / (STITCH_GROOVE * STITCH_GROOVE)) * live;

    vec4 paint = people_paint(mat.maps0.z);
    vec3 thread = mix(albedo * 1.45 + 0.012, paint.rgb, step(0.5, paint.a));
    albedo = mix(albedo * (1.0 - 0.22 * groove), thread, cover);

    // up the thread's round back, down into the groove it pulls
    float slope = off / STITCH_GROOVE * groove * 0.5 * seen * (1.0 - cover) - clamp(off / STITCH_THREAD, -1.0, 1.0) * 0.9 * cover;
    vec3 r1 = cross(py, n);
    vec3 r2 = cross(n, px);
    float det = dot(px, r1);
    vec3 grad = (r1 * change.x + r2 * change.y) * side / (abs(det) < 1e-14 ? 1e-14 : det);
    // the map is blurred at the end of a row: a slope there is no steeper than the row's own
    grad /= max(1.0, length(grad));
    n = normalize(n - grad * slope);
}

#endif
