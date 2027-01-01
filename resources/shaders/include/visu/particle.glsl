/**
 * Particles (visu::graphics::ParticleField): the rows the step and the draw share. A particle keeps where it
 * is, how it moves, its age and the number everything else about it is worked out from; what it looks like
 * comes from its layer. Mirrors ParticleGpu, ParticleSourceGpu and ParticleLayerGpu (std430).
 */
#ifndef VISU_PARTICLE_GLSL
#define VISU_PARTICLE_GLSL

// PARTICLE_BLOCK
#define PARTICLE_BLOCK 64u

struct Particle {
    vec3 at;
    // seconds, below zero for a slot nobody is in
    float age;
    vec3 way;
    uint seed;
};

struct ParticleSource {
    // the emitter's axes in the world with their scale; w the layer's row, the floor's height, how much of
    // it is seen (it comes in over the last of its reach)
    vec4 across;
    vec4 up;
    vec4 along;
    // xyz where it stands, w seconds of this step
    vec4 at;
    // xyz where it stood a step ago, w seconds between two births
    vec4 before;
    // first slot, slots, the ring's place of the first birth of this step, births
    uvec4 ring;
    // the first birth's number, what to do (PARTICLE_*)
    uvec4 more;
    // seconds the last birth of this step is old, how many times its layer's size it is
    vec4 late;
};

// a step like any other; stand there as if it had burned for ever; begin with nothing
#define PARTICLE_STEP 0u
#define PARTICLE_WAKE 1u
#define PARTICLE_CLEAR 2u

#define PARTICLE_AIR 3.0

struct ParticleLayer {
    // colour over a life, w opacity
    vec4 tint[8];
    vec4 size[2];
    vec4 glow[2];
    // what glows, linear: rgb where the sheet is hardly hot and where it is hottest; w how much of what is
    // behind a glowing part shows through it, w how many times it is lit by day and lamps
    vec4 cool;
    vec4 hot;
    // x kind of place it is born in (PARTICLE_AIR: a box that stays round the emitter), y radius, z height, w radius
    // that stays free
    vec4 place;
    // least and most speed, half angle of the cone in radians, share of the emitter's own movement
    vec4 throwing;
    // least and most seconds, least and most times its size
    vec4 life;
    // metres a second squared upward, drag a second, share of the wind, strength of the eddies
    vec4 force;
    // eddies a metre, how fast they change, most turn at birth, most turning a second (radians)
    vec4 eddy;
    // material or -1, pictures across and down, times it plays them in a life
    vec4 sheet;
    // metres it fades before something, seconds it is drawn out over, pivot (0 middle, 1 foot), 1 stands up
    vec4 look;
    // bounce, what a bounce leaves of its slide, 1 with a floor, how ragged its rim is
    vec4 ground;
    // how far the pictures' movement goes between two of them, 1 begins its pictures anywhere, its width
    // by its height
    vec4 flow;
    // share of the sky's light it takes, times it lights up a second, share of that time it is lit
    vec4 extra;
};

uint particle_hash(uint x)
{
    x ^= x >> 16u;
    x *= 0x7feb352du;
    x ^= x >> 15u;
    x *= 0x846ca68bu;
    x ^= x >> 16u;
    return x;
}

// 0 to 1, the `n`th number of a particle
float particle_number(uint seed, uint n)
{
    return float(particle_hash(seed + n * 0x9E3779B9u) >> 8u) / 16777216.0;
}

float particle_life(vec4 life, uint seed)
{
    return mix(life.x, life.y, particle_number(seed, 1u));
}

#endif
