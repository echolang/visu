/**
 * The march through one height field, without a guard: include it once for each field, with
 *
 *     #define PARALLAX_HEIGHT stones_height   // float (vec2 off): the height `off` along the surface from the pixel
 *     #define PARALLAX_MARCH stones_march     // the name of the function this makes
 *
 * `eye` and `key` are unit vectors toward the eye and the light in the surface's frame, z along its normal. The
 * march takes a varying number of steps, so PARALLAX_HEIGHT samples at a stated mip (`parallax_lod`) or with
 * gradients taken before it, and whoever reads a map where it landed takes those gradients too.
 */
ParallaxHit PARALLAX_MARCH(ParallaxField f, vec3 eye, vec3 key)
{
    ParallaxHit hit;
    hit.held = 0.0;
    hit.open = 1.0;
    // the floor keeps a flat look from sliding across whole stones
    vec2 slide = eye.xy / max(eye.z, 0.25);
    float steps = floor(mix(f.steps, f.least, clamp(eye.z, 0.0, 1.0)));
    float down = (f.top - f.low) / steps;
    float ray = f.top;
    vec2 at = slide * ray;
    float h = PARALLAX_HEIGHT(at);
    float ray_was = ray;
    float h_was = h;
    for (int i = 0; i < PARALLAX_MAX_STEPS; i++) {
        if (float(i) >= steps || ray <= h) {
            break;
        }
        ray_was = ray;
        h_was = h;
        ray -= down;
        at = slide * ray;
        h = PARALLAX_HEIGHT(at);
    }
    // the side of a stone is steep: halve the last step until it is met, or it shows in stripes
    if (ray <= h && ray_was > ray) {
        for (int i = 0; i < PARALLAX_HALVINGS; i++) {
            float half_way = (ray + ray_was) * 0.5;
            float there = PARALLAX_HEIGHT(slide * half_way);
            if (half_way <= there) {
                ray = half_way;
                h = there;
            } else {
                ray_was = half_way;
                h_was = there;
            }
        }
        float under = h - ray;
        ray = mix(ray, ray_was, clamp(under / max(under + ray_was - h_was, 1e-6), 0.0, 1.0));
    }
    at = slide * ray;
    hit.at = at;

    if (f.gap_share > 0.0) {
        float here = min(ray, h);
        float over = 0.0;
        for (int i = 0; i < 4; i++) {
            vec2 side = vec2(i < 2 ? 1.0 : -1.0, (i & 1) == 0 ? 1.0 : -1.0) * f.gap;
            over += clamp(PARALLAX_HEIGHT(at + side) - here, 0.0, f.gap_most);
        }
        hit.open = 1.0 - f.gap_share * smoothstep(0.0, 1.0, over / (f.gap * 2.0));
    }

    if (f.shade > 0.0 && key.z > 0.02) {
        // up toward the light until nothing is higher
        float from = max(ray, f.low) + f.lift;
        vec2 run = key.xy / max(key.z, 0.12);
        float left = f.top - from;
        for (int i = 1; i <= PARALLAX_SHADE_STEPS && left > f.lift * 0.3 && hit.held < 1.0; i++) {
            // closer together at the foot, where most shadows begin
            float k = float(i) / float(PARALLAX_SHADE_STEPS);
            float up = left * k * k;
            float past = PARALLAX_HEIGHT(at + run * up) - (from + up);
            hit.held = max(hit.held, past / (f.soft * (0.35 + k)));
        }
        hit.held = clamp(hit.held, 0.0, 1.0) * f.shade;
    }
    return hit;
}

#undef PARALLAX_HEIGHT
#undef PARALLAX_MARCH
