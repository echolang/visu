/**
 * What the skinned G-buffer programs make of a person's skin, hair and eyes (Material.people).
 * The material row keeps the look where a plain material has parallax, glow and maps a person's
 * surface has none of (visu::graphics::ModelBank.peopleRow):
 *
 *   base_color.rgb  tint; the eye's iris          emissive.rgb  the hair's tips; the iris' ring
 *   factors.y       freckles; the pupil; strands  factors.w     moles; how red the white is
 *   uv_scale.zw     stubble, redness              surface.xyz   oil, lip gloss, age
 *   emissive.rgb    skin: sunburn, dirt, sweat    detail.z      skin: the form map's slot (0 none)
 *   detail.w        skin: the line round the eyes
 *   maps1.x maps0.z the mask and the marks map    maps0.w maps1.yzw  lips, lids, cheeks, brows
 *
 * What the light pass reads back (visu/people_light.glsl): a skin's finish byte says how much
 * light comes through it, a hair's metallic byte which way the strand runs from root to tip, about
 * the normal, its albedo the root of its colour, its finish byte a number of the strand's own and its roughness how deep it lies.
 */
#ifndef VISU_PEOPLE_SURFACE_GLSL
#define VISU_PEOPLE_SURFACE_GLSL

// how much of the roughness byte tells a strand on top from one deep among the others
const float HAIR_OPEN = 0.15;

struct PersonPixel {
    vec3 albedo;
    vec3 normal;
    float roughness;
    float metallic;
    float finish;
    float ao;
    uint id;
};

vec4 people_paint(uint bits)
{
    vec4 c = unpackUnorm4x8(bits);
    return vec4(c.rgb * c.rgb, c.a);
}

// two directions square to `n`, the same wherever they are asked for
void people_frame(vec3 n, out vec3 a, out vec3 b)
{
    a = abs(n.y) < 0.95 ? normalize(cross(vec3(0.0, 1.0, 0.0), n)) : normalize(cross(vec3(1.0, 0.0, 0.0), n));
    b = cross(n, a);
}

#ifdef VISU_MATERIAL_TABLE_GLSL
float people_hash(vec2 p)
{
    vec3 q = fract(vec3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float people_noise(vec2 p)
{
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(people_hash(i), people_hash(i + vec2(1.0, 0.0)), f.x),
               mix(people_hash(i + vec2(0.0, 1.0)), people_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// `smooth_by` is the length the normal map's mean normal has left: short where many lie in a pixel
PersonPixel people_skin(ModelMaterial mat, int flags, vec2 uv, vec3 albedo, vec3 n, vec3 t, vec3 b, float smooth_by)
{
    PersonPixel p;
    vec4 mask = (flags & PEOPLE_MASK) != 0 ? table_sample(mat.maps1.x, MODEL_TABLE_SAMPLER, uv) : vec4(0.0);
    vec4 marks = (flags & PEOPLE_MARKS) != 0 ? table_sample(mat.maps0.z, MODEL_TABLE_SAMPLER, uv) : vec4(0.0, 0.0, 0.0, 0.18);
    vec4 lips = people_paint(mat.maps0.w);
    vec4 lids = people_paint(mat.maps1.y);
    vec4 cheeks = people_paint(mat.maps1.z);
    vec4 brows = people_paint(mat.maps1.w);

    // how open, oily and wet the place is; the body has no such map
    vec4 form = vec4(0.5, 0.5, 1.0, 0.12);
    if (mat.detail.z > 0.0) {
        form = table_sample(uint(mat.detail.z + 0.5), MODEL_TABLE_SAMPLER, uv);
        vec2 lean = (form.rg * 2.0 - 1.0) * mat.surface.z;
        n = normalize(n + t * lean.x + b * lean.y);
    }
    float oily = clamp(form.a * 2.0, 0.0, 1.0);
    float wet = clamp(form.a * 2.0 - 1.0, 0.0, 1.0);

    // blood shows where the skin is thin, more so on fair skin
    float flush = mat.uv_scale.w * clamp(0.25 + mask.b * 0.6 + marks.a * 1.1 + oily * 0.25, 0.0, 1.3);
    albedo *= mix(vec3(1.0), vec3(1.08, 0.70, 0.72), flush);
    // lips are redder than any skin about them
    albedo *= mix(vec3(1.0), vec3(1.0, 0.82, 0.86), mask.r);
    albedo *= mix(vec3(1.0), vec3(0.60, 0.40, 0.29), marks.r * mat.factors.y);
    albedo *= mix(vec3(1.0), vec3(0.30, 0.19, 0.15), marks.g * mat.factors.w);
    albedo = mix(albedo, cheeks.rgb, mask.b * cheeks.a * 0.75);
    // the lids' channel holds two things: up to 0.7 the shadow, over it the line along the lashes
    albedo = mix(albedo, lids.rgb, min(mask.g / 0.7, 1.0) * lids.a);
    float line = clamp((mask.g - 0.7) / 0.25, 0.0, 1.0) * mat.detail.w;
    albedo = mix(albedo, vec3(0.011, 0.007, 0.006), line);
    // paint on lips keeps their creases
    float crease = clamp(dot(albedo, vec3(0.333)) / max(dot(mat.base_color.rgb, vec3(0.333)) * 0.30, 1e-3), 0.5, 1.3);
    albedo = mix(albedo, lips.rgb * crease, mask.r * lips.a);
    // roots under the skin and hair over it: over 1 the gaps between the dots close
    float roots = min(marks.b * mat.uv_scale.z, 1.0);
    albedo = mix(albedo, albedo * 0.26 + brows.rgb * 0.45, roots * 0.88);
    albedo = mix(albedo, brows.rgb, mask.a * brows.a);

    // the sun burns what stands out, dirt sits where the skin is touched and in its folds
    float burnt = mat.emissive.r * clamp(oily * 0.9 + mask.b * 0.8 + 0.15, 0.0, 1.0) * form.b;
    albedo *= mix(vec3(1.0), vec3(1.02, 0.60, 0.56), burnt * 0.8);
    float dirt = 0.0;
    if (mat.emissive.g > 0.0) {
        // a film of dust all over, thicker in streaks and folds, and rubbed off what stands out
        float smear = people_noise(uv * vec2(9.0, 5.0)) * 0.45 + people_noise(uv * vec2(38.0, 17.0)) * 0.35 + people_noise(uv * 190.0) * 0.20;
        smear += (1.0 - form.b) * 0.45 - oily * 0.12;
        dirt = 0.22 + 0.78 * smoothstep(0.35, 0.95, smear);
        dirt *= mat.emissive.g * 0.62 * (1.0 - mask.r * 0.6) * (1.0 - wet);
        albedo = mix(albedo, vec3(0.150, 0.098, 0.060) * (0.75 + 0.5 * people_noise(uv * 420.0)), dirt);
    }
    // the wet edge of the lids is bare flesh
    albedo = mix(albedo, albedo * vec3(1.15, 0.72, 0.66) + vec3(0.05, 0.015, 0.012), wet * (0.8 - 0.6 * mat.detail.w));

    p.albedo = albedo;
    p.normal = n;
    p.ao = form.b;
    float shine = clamp(oily * (0.35 + mat.surface.x) + mat.surface.x * 0.25 + mat.emissive.b * (0.4 + 0.6 * oily), 0.0, 1.0);
    p.roughness = mix(0.62, 0.34, shine);
    p.roughness = mix(p.roughness, 0.85, dirt);
    p.roughness = mix(p.roughness, mix(0.48, 0.22, mat.surface.y), mask.r);
    p.roughness = mix(p.roughness, 0.7, max(roots, mask.a * brows.a) * 0.6);
    p.roughness = mix(p.roughness, 0.18, wet);
    // pores too small for a pixel spread its highlight instead of sparkling
    p.roughness = min(sqrt(p.roughness * p.roughness + 0.5 * clamp(1.0 - smooth_by, 0.0, 0.3)), 1.0);
    p.metallic = 0.0;
    p.finish = 1.0 - marks.a * 0.49;
    p.id = GBUFFER_ID_SKIN;
    return p;
}

// The strand sheet: red light and dark round a half, green the strand's own number, blue which way
// its round side leans across the lock. `v` runs from the tip up to the root.
PersonPixel people_hair(ModelMaterial mat, vec3 strand, vec3 n, vec3 across, vec3 up, float where)
{
    PersonPixel p;
    vec3 along = -up;
    vec3 color = mix(mat.base_color.rgb, mat.emissive.rgb, smoothstep(0.25, 1.0, where));
    // no head has hair of one colour
    color *= 1.0 + (strand.g - 0.5) * (0.60 + 0.5 * mat.factors.y);
    // kept as its root: eight bits of black hair are three steps of red, green and blue, and every
    // strand would round to a hue of its own. people_begin and groundglow.frag square it
    p.albedo = sqrt(clamp(color * mix(1.0, strand.r * 2.0, 0.8), 0.0, 1.0));
    n = normalize(n + across * (strand.b - 0.5) * 1.3);
    p.normal = n;
    // what lies deep among the others does not glint: 1 there, HAIR_OPEN less on top
    p.roughness = 1.0 - HAIR_OPEN * smoothstep(0.18, 0.80, strand.r);
    vec3 a, b;
    people_frame(n, a, b);
    p.metallic = atan(dot(along, b), dot(along, a)) / 6.2831853 + 0.5;
    p.finish = strand.g;
    p.ao = 1.0;
    p.id = GBUFFER_ID_HAIR;
    return p;
}

// uv of the eyeball: the middle of the pupil at a half, 0.2 of it a centimetre
const float EYE_UV_METRE = 20.0;
const float EYE_IRIS = 0.116;

PersonPixel people_eye(ModelMaterial mat, vec2 uv, vec3 white, vec3 n, vec3 t, vec3 b, vec3 to_eye)
{
    PersonPixel p;
    vec2 d = uv - 0.5;
    float r = length(d);
    float cornea = 1.0 - smoothstep(EYE_IRIS * 0.94, EYE_IRIS * 1.12, r);

    // look through the cornea onto the iris behind it
    vec3 ray = refract(-normalize(to_eye), n, 1.0 / 1.376);
    float behind = 0.0026 * max(1.0 - r * r / (EYE_IRIS * EYE_IRIS), 0.0);
    vec2 shift = vec2(dot(ray, t), dot(ray, b)) / max(-dot(ray, n), 0.25) * behind * EYE_UV_METRE;
    vec2 q = (d + shift) / EYE_IRIS;
    float s = length(q);
    vec4 iris = table_sample(mat.maps1.x, MODEL_TABLE_SAMPLER, q * 0.5 + 0.5);
    float pupil = mix(0.24, 0.52, mat.factors.y);
    vec3 color = mix(mat.base_color.rgb, mat.emissive.rgb, smoothstep(0.62, 0.98, s) * 0.8);
    // pale fibres over a dark ground: squared, so the gaps between them stay deep
    color *= 0.14 + 1.7 * iris.r * iris.r;
    color = mix(color, color * vec3(1.55, 1.12, 0.62) + vec3(0.035, 0.019, 0.003), iris.g * 0.6);
    color *= mix(vec3(1.0), vec3(1.12, 0.95, 0.80), clamp(iris.b * 2.0 - 1.0, 0.0, 1.0));
    color *= smoothstep(pupil - 0.02, pupil + 0.035, s);
    color *= 1.0 - 0.80 * smoothstep(0.80, 1.00, s);

    // the white is no white: greyer than it looks, redder toward the corners. What the lids do to it
    // the light pass sees (people_light.glsl)
    white = mix(white, white * vec3(1.02, 0.72, 0.68), mat.factors.w) * 0.62;
    white *= mix(vec3(1.0), vec3(0.95, 0.62, 0.55), smoothstep(0.17, 0.30, abs(d.x)));
    p.albedo = mix(white, color, cornea);
    // the cornea stands out from the ball, rounder than it: twice as far as the mesh has it
    float bulge = cornea * smoothstep(1.25, 0.9, r / EYE_IRIS);
    p.normal = normalize(n + (t * d.x + b * d.y) * 2.6 * bulge);
    p.roughness = mix(0.20, 0.07, cornea);
    p.metallic = 0.0;
    p.finish = 1.0;
    p.ao = 1.0;
    p.id = GBUFFER_ID_EYE;
    return p;
}

#endif

#endif
