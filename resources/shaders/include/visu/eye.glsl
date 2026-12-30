/**
 * An eye: a wet clear skin that mirrors, and under it an iris in a hollow and a white that light goes
 * into. The G-buffer has the skin's normal where every surface has its own, and the normal of what
 * lies under it in the bytes of occlusion and finish, which an eye has no use for; the alpha of the
 * albedo says how much of it is iris and no white. Include it after visu/people_surface.glsl.
 */
#ifndef VISU_EYE_GLSL
#define VISU_EYE_GLSL

#include "visu/octahedron.glsl"

// uv of the eyeball: the middle of the pupil at a half, so much of it a metre
const float EYE_UV_METRE = 21.7;
const float EYE_IRIS = 0.116;
// how fast the ball and its cornea turn away from the way it looks: the sine a step of uv
const float EYE_TURNS = 5.5;
// what tears and cornea bend light by
const float EYE_BENDS = 1.0 / 1.376;

// a direction as the two bytes an eye keeps it in, and back
vec2 eye_pack(vec3 n)
{
    return octahedron(n) * 0.5 + 0.5;
}

vec3 eye_unpack(vec2 p)
{
    p = p * 2.0 - 1.0;
    vec3 n = vec3(p, 1.0 - abs(p.x) - abs(p.y));
    float under = max(-n.z, 0.0);
    n.xy += vec2(n.x >= 0.0 ? -under : under, n.y >= 0.0 ? -under : under);
    return normalize(n);
}

#ifdef VISU_MATERIAL_TABLE_GLSL
struct EyePixel {
    vec3 albedo;
    vec3 normal;
    // the normal of what lies under the wet skin
    vec3 inner;
    float roughness;
    // 1 where one looks through the cornea, 0 on the white
    float iris;
};

EyePixel eye_surface(ModelMaterial mat, vec2 uv, vec3 white, vec3 n, vec3 t, vec3 b, vec3 to_eye)
{
    EyePixel p;
    vec2 d = uv - 0.5;
    float r = length(d);
    float out_ = r / EYE_IRIS;
    // the clear and the white go over into each other over a millimetre
    p.iris = 1.0 - smoothstep(0.90, 1.17, out_);

    // `b` goes up the picture and v down. Out from the middle of the pupil, along the ball
    vec3 outward = r > 1e-4 ? (t * d.x - b * d.y) / r : t;
    float turned = min(r * EYE_TURNS, 0.7);
    // where the eye looks: the iris lies square to that, not to the piece of cornea before it
    vec3 looks = normalize(n * sqrt(1.0 - turned * turned) - outward * turned);
    vec3 right = normalize(t - looks * dot(t, looks));
    vec3 down = cross(looks, right);
    down *= dot(down, b) > 0.0 ? -1.0 : 1.0;

    // look through the cornea onto the iris behind it
    vec3 ray = refract(-normalize(to_eye), n, EYE_BENDS);
    float behind = 0.0029 * max(1.0 - out_ * out_, 0.0);
    vec2 shift = vec2(dot(ray, right), dot(ray, down)) / max(-dot(ray, looks), 0.25) * behind * EYE_UV_METRE;
    vec2 q = (d + shift) / EYE_IRIS;
    float s = length(q);
    vec4 iris = table_sample(mat.maps1.x, MODEL_TABLE_SAMPLER, q * 0.5 + 0.5);
    float pupil = mix(0.24, 0.52, mat.factors.y);
    vec3 color = mix(mat.base_color.rgb, mat.emissive.rgb, smoothstep(0.70, 1.02, s) * 0.7);
    // pale fibres over a dark ground: squared, so the gaps between them stay deep
    color *= 0.16 + 2.3 * iris.r * iris.r;
    color = mix(color, color * vec3(1.55, 1.12, 0.62) + vec3(0.035, 0.019, 0.003), iris.g * 0.6);
    color *= mix(vec3(1.0), vec3(1.12, 0.95, 0.80), clamp(iris.b * 2.0 - 1.0, 0.0, 1.0));
    color *= smoothstep(pupil - 0.015, pupil + 0.045, s);
    // where it ends the white begins to lie over it, blue as all that is thin over dark
    color = mix(color, color * 0.35 + vec3(0.010, 0.014, 0.020), smoothstep(0.80, 1.04, s));

    // the white is no white: greyer than it looks, redder toward the corners. What the lids do to it
    // the light pass sees (people_light.glsl)
    white = mix(white, white * vec3(1.02, 0.72, 0.68), mat.factors.w) * 0.66;
    white *= mix(vec3(1.0), vec3(0.96, 0.70, 0.64), smoothstep(0.13, 0.34, abs(d.x)));
    white *= mix(vec3(0.66, 0.73, 0.83), vec3(1.0), smoothstep(1.02, 1.42, out_));
    p.albedo = mix(white, color, p.iris);

    // the iris is a shallow bowl, and its threads stand out of it
    const float STEP = 1.0 / 220.0;
    float here = iris.r;
    float gx = table_sample(mat.maps1.x, MODEL_TABLE_SAMPLER, (q + vec2(STEP * 2.0, 0.0)) * 0.5 + 0.5).r - here;
    float gy = table_sample(mat.maps1.x, MODEL_TABLE_SAMPLER, (q + vec2(0.0, STEP * 2.0)) * 0.5 + 0.5).r - here;
    vec3 bowl = looks - (right * q.x + down * q.y) * 0.42 - (right * gx + down * gy) * 2.2;
    p.inner = normalize(mix(n, normalize(bowl), p.iris));

    // the cornea stands out from the ball, rounder than it: twice as far as the mesh has it
    float bulge = smoothstep(1.25, 0.9, out_);
    vec3 skin = n + outward * r * 2.6 * bulge;
    // tears lie unevenly on the white
    // long soft swells: ripples a pixel or two wide only fray what is mirrored in them
    vec2 w = uv * vec2(46.0, 78.0);
    float film = people_noise(w);
    vec2 lies = vec2(people_noise(w + vec2(0.25, 0.0)), people_noise(w + vec2(0.0, 0.25))) - film;
    skin += (t * lies.x - b * lies.y) * 0.30 * (1.0 - bulge);
    p.normal = normalize(skin);
    // a mirror, but no finer than a pixel sees it
    vec3 dx = dFdx(n);
    vec3 dy = dFdy(n);
    float grain = min(dot(dx, dx) + dot(dy, dy), 0.18);
    p.roughness = sqrt(mix(0.0081, 0.0020, p.iris) + 0.25 * grain);
    return p;
}
#endif

/**
 * What gets out again of one light that goes through the wet skin (`N`) and falls on what lies under
 * it (`I`). The cornea is a lens: it bends light in from the side, so the far half of the iris is the
 * lighter one. The white is soft inside, red farthest.
 */
vec3 eye_under(vec3 N, vec3 I, vec3 L, float iris)
{
    float faces = dot(N, L);
    vec3 in_ = -refract(-L, N, EYE_BENDS);
    float lens = max(dot(I, in_), 0.0) * smoothstep(-0.05, 0.35, faces) * 1.15;
    vec3 soft = vec3(0.42, 0.30, 0.25);
    vec3 ball = max((dot(I, L) + soft) / ((1.0 + soft) * (1.0 + soft)), vec3(0.0));
    return mix(ball, vec3(lens), iris);
}

#endif
