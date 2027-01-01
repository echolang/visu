#version 450

// One tile of the cloud layer seen along the key light: r the share of it that comes through, g the
// share a look straight up gets through, b the share of the layer it is in a cloud for, which is how
// high the cloud stands there: the water mirror draws its clouds from it. The point is where the
// light leaves the layer's base.

layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 fragment_color;

#define VISU_CLOUD_SLOT 0
#define VISU_CLOUD_MAP_SLOT 0
#define VISU_CLOUD_SHAPE_SLOT 1
#include "visu/clouds.glsl"

// steps through the layer straight up, and at most under a low light
const float CLOUD_SHADOW_STEPS = 14.0;
const float CLOUD_SHADOW_MOST = 72.0;
// metres a step may move sideways: more, and a cloud's shade falls apart into slices
const float CLOUD_SHADOW_STRIDE = 60.0;

// x the share of the light through the layer along a line that moves `slope` sideways per metre up,
// y the share of that line inside a cloud
vec2 through(vec2 foot, vec2 slope)
{
    float steps = clamp(ceil(length(slope) * u_cloud_layer.y / CLOUD_SHADOW_STRIDE), CLOUD_SHADOW_STEPS, CLOUD_SHADOW_MOST);
    float step_up = 1.0 / steps;
    float sum = 0.0;
    for (int i = 0; i < int(steps); i++) {
        float h = (float(i) + 0.5) * step_up;
        float up = h * u_cloud_layer.y;
        vec2 at = foot + slope * up;
        vec2 place = cloud_place(at);
        if (place.x > 0.0) {
            sum += cloud_density(cloud_depth(vec3(at.x, u_cloud_layer.x + up, at.y), h, place, 1.0), h);
        }
    }
    float metres = u_cloud_layer.y * step_up * sqrt(1.0 + dot(slope, slope));
    // light scattered forward still comes down, so a cloud's thin edge shades less than it hides
    return vec2(exp(-sum * metres * u_cloud_shape.x * 0.35), sum * step_up);
}

void main()
{
    vec2 foot = v_uv / u_cloud_layer.z + u_cloud_wind.xy;
    // xy of the drift slot: how far this light leans (visu::graphics::cloudSlope)
    fragment_color = vec4(through(foot, u_cloud_drift.xy).x, through(foot, vec2(0.0)), 1.0);
}
