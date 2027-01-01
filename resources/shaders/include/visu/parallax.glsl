/**
 * Parallax occlusion with shadows: the look is marched down through a height field, and from where it lands on
 * toward the light, so what the heights show stands on its surface, hides what is behind it and throws its shadow.
 * This file holds what every march shares; `visu/parallax_march.glsl` is the march itself, included once for each
 * height field a program has.
 *
 * Everything is in one unit, whatever the caller measures its surface in (metres, tiles): offsets along the
 * surface and heights over it. Heights go round the mesh, so what is level does not move.
 *
 * What the heights hold back of the light goes into the alpha of the normal a writer puts into the G-buffer
 * (visu::graphics::KeyLightData), what they hide of the sky into its ambient occlusion.
 */
#ifndef VISU_PARALLAX_GLSL
#define VISU_PARALLAX_GLSL

// the most steps any caller may ask for, how often the last one is halved, and the steps toward the light
#define PARALLAX_MAX_STEPS 64
#define PARALLAX_HALVINGS 3
#define PARALLAX_SHADE_STEPS 5

// how much darker a colour is down between the heights, beside the sky it does not see
const float PARALLAX_GAP_COLOUR = 0.55;

struct ParallaxField {
    // the highest and the lowest it gets
    float top;
    float low;
    // steps of a look along the surface, and of one straight down
    float steps;
    float least;
    // how far round a place its neighbours are asked how much sky they take, how much one of them counts at most,
    // and the share of the sky all four can take, 0 to not ask
    float gap;
    float gap_most;
    float gap_share;
    // the share of the light they can take, 0 to march no shadow; the height a shadow's rim is soft over, and how
    // far over the surface it starts
    float shade;
    float soft;
    float lift;
};

struct ParallaxHit {
    // along the surface, from the pixel to what is seen there
    vec2 at;
    // the share of the light held back
    float held;
    // the share of the sky left, 1 on top
    float open;
};

// a field of `depth` from its lowest to its highest, `middle` of it under the surface, its other numbers in proportion
ParallaxField parallax_field(float depth, float middle, float steps, float gap_share, float shade)
{
    ParallaxField f;
    f.top = depth * (1.0 - middle);
    f.low = -depth * middle;
    f.steps = clamp(steps, 1.0, float(PARALLAX_MAX_STEPS));
    f.least = max(min(4.0, f.steps), f.steps * 0.4);
    f.gap = depth * 0.35;
    f.gap_most = depth * 0.7;
    f.gap_share = gap_share;
    f.shade = shade;
    f.soft = depth * 0.1;
    f.lift = depth * 0.04;
    return f;
}

// a vector in the frame of an orthonormal t, b, n basis
vec3 parallax_view(vec3 t, vec3 b, vec3 n, vec3 to_eye)
{
    return vec3(dot(to_eye, t), dot(to_eye, b), dot(to_eye, n));
}

// relief multiplier: 1 up close, 0 from `fade` metres on, a quarter of the way to blend
float parallax_fade(float dist, float fade)
{
    return 1.0 - smoothstep(0.75 * fade, fade, dist);
}

// the mip a march reads a height map of `size` texels at: one for all its looks, between the long and the short side
// of the pixel, as an anisotropic sampler would take many times as long
float parallax_lod(vec2 dx, vec2 dy, vec2 size)
{
    float a = dot(dx * size, dx * size);
    float b = dot(dy * size, dy * size);
    return max(0.25 * log2(max(a * b, 1e-12)), 0.0);
}

// what a colour is multiplied with where `open` of the sky is left
float parallax_dim(float open)
{
    return mix(1.0, open, PARALLAX_GAP_COLOUR);
}

#endif
