#version 450

// visu::graphics::Lightning, added to the picture: the clouds lit from inside round where it is, and the
// bolt between them and the land. What stands before it hides it.
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 o_color;

#include "visu/camera.glsl"
#include "visu/screen.glsl"

layout(std140, set = 0, binding = 0) uniform LightningUniforms {
    // xyz the bolt's foot seen from the eye, w how high over it the clouds hang
    vec4 u_foot;
    // x light of the clouds, y brightness of the bolt, z the seed, w metres to it
    vec4 u_power;
    // rgb the colour, w pixels of the G-buffer in one of the picture
    vec4 u_tint;
};

layout(set = 1, binding = 0) uniform sampler2D u_position;

float hash(float n)
{
    return fract(sin(n * 12.9898 + u_power.z * 78.233) * 43758.5453);
}

float hash2(vec2 p)
{
    return hash(dot(p, vec2(1.0, 57.31)));
}

float lumps(vec2 p)
{
    vec2 i = floor(p);
    vec2 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x), mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0, 1.0)), f.x), f.y);
}

// straight pieces between random points: a bolt has corners
float bends(float h, float size, float own)
{
    float at = h / size;
    float i = floor(at);
    return mix(hash(i + own), hash(i + 1.0 + own), at - i) - 0.5;
}

float way(float h, float own)
{
    return bends(h, 310.0, own) * 210.0 + bends(h, 97.0, own + 40.0) * 80.0 + bends(h, 29.0, own + 80.0) * 24.0
        + bends(h, 9.0, own + 120.0) * 7.0;
}

// one channel `off` metres beside it: the core, and the air it lights
float channel(float off, float core, float pixel)
{
    float wide = max(core, pixel * 0.55);
    float line = (1.0 - smoothstep(wide * 0.5, wide * 1.5, off)) * min(core / wide * 1.6, 1.0);
    return line + 0.035 * exp(-off / 14.0) + 0.012 * exp(-off / 70.0);
}

float bolt(vec3 dir, float seen, float projection)
{
    float metres = u_power.w;
    vec2 to = u_foot.xz / max(metres, 1.0);
    float ahead = dot(dir.xz, to);
    if (ahead < 0.2) {
        return 0.0;
    }
    float t = metres / ahead;
    if (seen < t) {
        return 0.0;
    }
    float side = dot(dir.xz, vec2(-to.y, to.x)) * t;
    float h = dir.y * t - u_foot.y;
    if (h < 0.0 || h > u_foot.w) {
        return 0.0;
    }

    float pixel = t * projection;
    float main_way = way(h, 0.0);
    float sum = channel(abs(side - main_way) * 0.8, 2.6, pixel);
    for (int i = 0; i < 5; i++) {
        float own = float(i) * 17.0 + 200.0;
        float from = u_foot.w * (0.3 + 0.6 * hash(own));
        float len = u_foot.w * (0.12 + 0.3 * hash(own + 1.0));
        float down = from - h;
        if (down < 0.0 || down > len) {
            continue;
        }
        float out_way = hash(own + 2.0) < 0.5 ? -1.0 : 1.0;
        float x = way(from, 0.0) + out_way * down * (0.35 + 0.6 * hash(own + 3.0)) + (way(h, own) - way(from, own)) * 0.5;
        sum += channel(abs(side - x) * 0.7, 1.4, pixel) * 0.45 * (1.0 - down / len);
    }
    // it comes out of the cloud, it does not begin at a line
    return sum * (1.0 - smoothstep(u_foot.w * 0.9, u_foot.w, h));
}

void main()
{
    vec4 position = textureLod(u_position, v_uv, 0.0);
    vec4 far = u_inverse_projection_view * vec4(ndc_from_uv(v_uv), 1.0, 1.0);
    vec3 dir = normalize(far.xyz / far.w - u_camera_position.xyz);
    float seen = position.a > 0.5 ? length(position.xyz) : 1e9;
    float light = 0.0;
    if (position.a < 0.5 && dir.y > -0.05) {
        // the underside of the deck along this ray, and how far that is from where it flashes
        float high = u_foot.w + u_foot.y;
        vec2 deck = dir.xz / max(dir.y, 0.03) * high;
        float off = distance(deck, u_foot.xz);
        float cloud = 0.45 + 1.1 * lumps(deck / 900.0) * lumps(deck / 310.0 + 9.0) + 0.25 * lumps(deck / 120.0);
        light = u_power.x * cloud * (exp(-off / 900.0) + 0.35 * exp(-off / 4500.0)) * smoothstep(-0.05, 0.06, dir.y);
        light /= 1.0 + u_power.w / 6000.0;
    }
    if (u_power.y > 0.0) {
        float projection = 2.0 / (abs(u_projection[1][1]) * u_resolution.y);
        light += bolt(dir, seen, projection) * u_power.y * 26.0 * exp(-u_power.w / 5000.0);
    }
    o_color = vec4(u_tint.rgb * light, 0.0);
}
