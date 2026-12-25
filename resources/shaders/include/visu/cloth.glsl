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

#endif
