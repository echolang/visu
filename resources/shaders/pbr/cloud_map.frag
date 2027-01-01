#version 450

// Fills the clouds' map from above once: r where a cloud stands, spread evenly over 0 to 1 so a
// threshold covers exactly that share of the sky, g how tall it grows, b the streaks of the high clouds.

layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 fragment_color;

#include "visu/cloud_noise.glsl"

// streaks along u: every octave runs across v many times for once along u, and repeats a whole number
// of times both ways, so the tile still joins itself
float streaks(vec2 uv)
{
    float bend = cloud_perlin(vec3(uv * 3.0, 0.5), 3, 31u) * 0.16 + cloud_perlin(vec3(uv * 7.0, 0.5), 7, 32u) * 0.05;
    vec2 at = vec2(uv.x + bend * 0.5, uv.y + bend);
    float sum = 0.50 * cloud_perlin(vec3(at * vec2(4.0, 12.0), 0.5), 4, 33u);
    sum += 0.42 * cloud_perlin(vec3(at * vec2(5.0, 30.0), 0.5), 5, 34u);
    sum += 0.30 * cloud_perlin(vec3(at * vec2(9.0, 63.0), 0.5), 9, 35u);
    sum += 0.20 * cloud_perlin(vec3(at * vec2(16.0, 128.0), 0.5), 16, 36u);
    float fields = cloud_perlin(vec3(uv * 4.0, 0.5), 4, 37u) + 0.5 * cloud_perlin(vec3(uv * 9.0, 0.5), 9, 38u);
    return clamp(0.5 + 0.9 * sum + 0.55 * fields, 0.0, 1.0);
}

void main()
{
    vec3 p = vec3(v_uv, 0.5);
    // pushed about, so no cloud is round and no two meet along a straight line
    vec2 push = vec2(cloud_perlin(p * 9.0, 9, 21u), cloud_perlin(p * 9.0, 9, 22u)) * 0.022
        + vec2(cloud_perlin(p * 37.0, 37, 23u), cloud_perlin(p * 37.0, 37, 24u)) * 0.007;
    vec2 at = v_uv + push;
    float groups = cloud_perlin(p * 3.0, 3, 3u) * 0.7 + cloud_perlin(p * 7.0, 7, 4u) * 0.5;
    float big = cloud_worley(vec3(at * 13.0, 0.5), 13, 5u);
    float middle = cloud_worley(vec3(at * 23.0, 0.5), 23, 6u) * 0.86;
    float small = cloud_worley(vec3(at * 41.0, 0.5), 41, 7u) * 0.66;
    float raw = max(max(big, middle), small) + groups * 0.42;
    // the share of the map that lies lower: a logistic spread fitted to the filled map
    float even = 1.0 / (1.0 + exp(-9.6 * (raw - 0.599)));
    // a wide cloud grows tall, a small one stays low
    float tall = 0.05 + 0.75 * big + 0.8 * cloud_perlin(p * 11.0, 11, 8u) + groups * 0.25;
    fragment_color = vec4(even, clamp(tall, 0.0, 1.0), streaks(v_uv), 1.0);
}
