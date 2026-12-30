/**
 * How much of what is all round it a place on a person sees past the person: hat, brow, nose, hair
 * (visu::graphics::SelfShade, which writes it into the two last words of a vertex, where cloth has
 * how its weights change). Skin holds the share it sees, a mean and a way; hair the strands over it.
 */
#ifndef VISU_SELF_SHADE_GLSL
#define VISU_SELF_SHADE_GLSL

const uint SHADE_MARK = 0x80000000u;
const uint SHADE_HAIR = 0x40000000u;

// xyz the way in the world, w the mean; for hair minus one minus the strands. A vertex without any is
// skin that sees everything before it, so what lies between it and its neighbours goes over softly
vec4 self_shade_unpack(uvec2 bits, mat3 rotation, vec3 normal)
{
    if ((bits.x & SHADE_MARK) == 0u) {
        return vec4(normal * 0.75, 0.5);
    }
    bool hair = (bits.x & SHADE_HAIR) != 0u;
    vec3 way = vec3(bitfieldExtract(int(bits.x), 0, 10), bitfieldExtract(int(bits.x), 10, 10), bitfieldExtract(int(bits.x), 20, 10)) / 511.0;
    float mean = float(bits.y & 0xFFFFu) / 65535.0;
    // a joint only turns it
    float size = length(way);
    way = size > 1e-4 ? normalize(rotation * way) * size : vec3(0.0);
    return hair ? vec4(way * 12.0, -1.0 - mean * 16.0) : vec4(way, mean);
}

// how many strands lie between a place in the hair and what it faces
float self_shade_strands(vec4 shade, vec3 n)
{
    vec3 to = n + vec3(0.0, 0.5, 0.0);
    return shade.w > 0.0 ? 0.0 : max(-1.0 - shade.w + dot(shade.xyz, to * inversesqrt(max(dot(to, to), 1e-4))), 0.0);
}

// what that leaves of the light all round: fair hair passes far more on than black
float self_shade_hair(float strands, vec3 color)
{
    float fair = sqrt(clamp(dot(color, vec3(0.30, 0.59, 0.11)), 0.0, 1.0));
    return max(exp(-strands * mix(0.50, 0.16, fair)), 0.05);
}

// x the share of the light all round that skin facing `n` on a surface facing `flat_` takes, y how much
// farther up (or down, below zero) that light comes from than it would
vec2 self_shade_skin(vec4 shade, vec3 n, vec3 flat_)
{
    float whole = max(0.5 + 0.5 * dot(flat_, n), 0.05);
    float share = clamp((shade.w + dot(shade.xyz, n) * (2.0 / 3.0)) / whole, 0.0, 1.0);
    float size = length(shade.xyz);
    float lean = size > 1e-3 ? shade.y / size - flat_.y : 0.0;
    // where hardly anything is hidden the way says nothing
    return vec2(share, clamp(lean, -1.0, 1.0) * smoothstep(0.0, 0.15, 1.0 - share));
}

// a lean in the albedo's alpha, where 1 is none at all
float self_shade_pack(float lean)
{
    return abs(lean) < 1.0 / 126.0 ? 1.0 : (round(lean * 126.0) + 127.0) / 255.0;
}

float self_shade_lean(float alpha)
{
    return alpha > 0.997 ? 0.0 : (alpha * 255.0 - 127.0) / 126.0;
}

#endif
