/**
 * Dirt, cracks and lost paint over a rigid model's own surface (visu::components::SurfaceWear).
 * Everything is worked out from the place in the whole the model is part of (visu/surface.glsl), so
 * a wall of many parts is dirty as one wall. The includer includes visu/surface.glsl and
 * visu/material_table.glsl, and calls this only for a row that has any.
 */
#ifndef VISU_WEAR_GLSL
#define VISU_WEAR_GLSL

// linear colours: dry dust, wet filth, the bare render under a limewash
const vec3 WEAR_DUST = vec3(0.150, 0.127, 0.098);
const vec3 WEAR_FILTH = vec3(0.034, 0.029, 0.023);
// what settles on a floor: grey dust and trodden, dried mud. As dark as filth on a wall it reads as tar
const vec3 WEAR_SETTLED = vec3(0.290, 0.220, 0.145);
const vec3 WEAR_MUD = vec3(0.125, 0.086, 0.050);
const vec3 WEAR_RENDER = vec3(0.270, 0.215, 0.155);
// metres of a storey: dirt splashes up from its foot
const float WEAR_STOREY = 3.2;

// the noise lies on a lattice, and one square to the walls and tiles shows as squares: each reading
// gets a lattice of its own, askew to them all
const mat3 WEAR_ASKEW = mat3(0.7428, 0.5571, -0.3714, -0.6247, 0.3773, -0.6836, -0.2407, 0.7398, 0.6283);

// three readings from hand to wall size, 0..1. `fine` is how much of the smallest still shows
float wear_field(vec3 p, float fine, out float grit)
{
    vec3 q = WEAR_ASKEW * p;
    vec3 r = WEAR_ASKEW * q;
    // small specks bend the large patches' rims
    grit = mix(0.5, surface_noise(r * 26.0 + 5.0) * 0.6 + surface_noise(q * 61.0 + 11.0) * 0.4, fine);
    return surface_noise(q * 1.3) * 0.44 + surface_noise(r * 4.7 + 31.0 + grit * 0.7) * 0.32 + grit * 0.24;
}

// `wear` the row's code, `p` the place in the whole, `up` the way the mesh faces in y. Only what is
// `brittle`, stone and plaster, cracks; wood and cloth just fade
void surface_wear(uint wear, bool brittle, vec3 p, float up, int flags, vec3 dx, vec3 dy, inout vec3 n, inout vec3 albedo, inout float roughness, inout float ao)
{
    float grime = float(wear & 0xFFu) / 255.0;
    float cracks = float((wear >> 8u) & 0xFu) / 15.0;
    float peel = float((wear >> 12u) & 0xFu) / 15.0;
    float pixel = max(length(dx), length(dy));
    float fine = 1.0 - smoothstep(0.010, 0.035, pixel);
    float grit;
    float field = wear_field(p, fine, grit);
    float rise = 0.0;

    if (peel > 0.0 && (flags & MODEL_PEELS) != 0) {
        // flakes hold on in the middle of the wall longest
        float flake = field + (surface_noise(WEAR_ASKEW * p * 9.0 + 71.0) - 0.5) * 0.18 * fine;
        float edge = mix(0.05, 0.56, peel);
        float bare = 1.0 - smoothstep(edge - 0.012 - pixel, edge + 0.012 + pixel, flake);
        // the lip of what is left throws a thin shadow
        float lip = (1.0 - smoothstep(0.0, 0.030, abs(flake - edge + 0.018))) * fine;
        albedo = mix(albedo * mix(vec3(1.0), vec3(0.93, 0.89, 0.81), peel), WEAR_RENDER * (0.72 + 0.56 * grit), bare);
        ao *= 1.0 - 0.45 * lip;
        roughness = mix(roughness, 0.97, bare);
        rise -= bare * 0.004;
    }

    if (cracks > 0.0) {
        vec3 bend = p + (surface_noise(p * 2.1 + 9.0) - 0.5) * 0.5;
        float line = abs(surface_noise(bend * 2.6 + 53.0) - 0.5);
        float wide = 0.010 * cracks + pixel * 0.8;
        float crack = (1.0 - smoothstep(wide * 0.35, wide, line)) * min(1.0, 0.012 / max(pixel, 1e-4)) * smoothstep(0.42, 0.62, field);
        crack *= brittle ? cracks : 0.0;
        albedo *= mix(1.0, 0.22, crack);
        // weather bleaches and stains besides
        albedo *= mix(vec3(1.0), mix(vec3(0.66, 0.62, 0.56), vec3(1.02, 1.0, 0.95), smoothstep(0.35, 0.65, field)), 0.75 * cracks);
        ao *= 1.0 - 0.5 * crack;
        rise -= crack * 0.006;
    }

    if (grime > 0.0) {
        float wall = 1.0 - smoothstep(0.35, 0.75, abs(up));
        float foot = fract(p.y / WEAR_STOREY + 0.001) * WEAR_STOREY;
        // rain and hands: runs down a wall, splashes at its foot, a coat on whatever lies flat
        float runs = surface_noise(vec3(p.x * 7.0, p.y * 0.55, p.z * 7.0) + 17.0);
        float hold = field + wall * ((runs - 0.5) * 0.34 + 0.20 * exp(-foot * 2.2)) + (1.0 - wall) * 0.06;
        // at 1 nothing is left clean, at a half it stands in patches, at 0 the last specks go
        float edge = mix(1.02, -0.10, pow(grime, 0.8));
        float cover = smoothstep(edge - 0.02, edge + 0.20, hold);
        float thick = cover * mix(0.34, 0.86, smoothstep(0.32, 0.80, hold)) * mix(0.75, 1.0, grime);
        float lies = smoothstep(0.35, 0.75, up);
        vec3 dirt = mix(mix(WEAR_DUST, WEAR_SETTLED, lies), mix(WEAR_FILTH, WEAR_MUD, lies), smoothstep(0.40, 0.85, hold * 0.8 + grit * 0.25)) * (0.75 + 0.5 * grit);
        // thin dirt stains, thick dirt covers
        albedo = mix(albedo * mix(vec3(1.0), vec3(0.56, 0.51, 0.44), cover), dirt, thick);
        roughness = mix(roughness, 0.95, thick);
        rise += thick * (0.4 + grit) * 0.0015;
    }

    // the steps in what was laid on, as a tilt of the normal (Mikkelsen's surface gradient)
    if (fine > 0.0) {
        vec3 r1 = cross(dy, n);
        vec3 r2 = cross(n, dx);
        float det = dot(dx, r1);
        vec3 slope = (dFdx(rise) * r1 + dFdy(rise) * r2) * sign(det);
        n = normalize(abs(det) * n - slope * fine);
    }
}

#endif
