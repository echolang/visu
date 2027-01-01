#include "image.h"

#include <math.h>
#include <string.h>
#if !defined(_WIN32)
#include <pthread.h>
#endif

/* A level with fewer blocks is done before a thread has started. */
#define THREAD_BLOCKS 4096
#define THREADS 8

static const int k_w4[16] = {
    0, 4, 9, 13, 17, 21, 26, 30, 34, 38, 43, 47, 51, 55, 60, 64
};

static void put_bits(uint8_t *block, int start, int n, uint32_t val)
{
    int i = 0;

    while (i < n) {
        if ((val & (1u << i)) != 0) {
            int b = start + i;
            block[b >> 3] = (uint8_t)(block[b >> 3] | (uint8_t)(1u << (b & 7)));
        }

        i = i + 1;
    }
}

static void sample_block(
    const uint8_t *rgba,
    int32_t w,
    int32_t h,
    int32_t x0,
    int32_t y0,
    uint8_t px[16][4]
)
{
    int i = 0;

    while (i < 16) {
        int32_t x = x0 + (i & 3);
        int32_t y = y0 + (i >> 2);
        if (x >= w) {
            x = w - 1;
        }
        if (y >= h) {
            y = h - 1;
        }
        if (x < 0) {
            x = 0;
        }
        if (y < 0) {
            y = 0;
        }

        const uint8_t *s = rgba + (((y * w) + x) * 4);
        px[i][0] = s[0];
        px[i][1] = s[1];
        px[i][2] = s[2];
        px[i][3] = s[3];
        i = i + 1;
    }
}

/*
 * BC7 mode 6: one line through RGBA, seven bits a channel and one low bit for a whole endpoint,
 * sixteen steps between the two.
 */
typedef struct
{
    int e0[4];
    int e1[4];
    int idx[16];
    int err;
} line6;

/* Seven bits and the endpoint's shared low bit, the nearest to `v`. */
static int quant7(float v, int low)
{
    int q = (int)(((v - (float)low) * 0.5f) + 0.5f);
    if (q < 0) {
        q = 0;
    }
    if (q > 127) {
        q = 127;
    }

    return (q << 1) | low;
}

static int off_by(const float e[4], int low, int q[4])
{
    float sum = 0.0f;
    int c = 0;

    while (c < 4) {
        q[c] = quant7(e[c], low);
        float d = (float)q[c] - e[c];
        sum = sum + (d * d);
        c = c + 1;
    }

    return (int)(sum * 256.0f);
}

/* Round both ends, give every texel its nearest step and keep the line when it beats `best`. */
static void try_line(const uint8_t px[16][4], const float a[4], const float b[4], line6 *best)
{
    line6 now;
    int other[4];
    int c = 0;

    int odd = off_by(a, 1, now.e0);
    if (off_by(a, 0, other) < odd) {
        memcpy(now.e0, other, sizeof(other));
    }
    odd = off_by(b, 1, now.e1);
    if (off_by(b, 0, other) < odd) {
        memcpy(now.e1, other, sizeof(other));
    }

    int step[16][4];
    int t = 0;
    while (t < 16) {
        c = 0;
        while (c < 4) {
            step[t][c] = ((now.e0[c] * (64 - k_w4[t])) + (now.e1[c] * k_w4[t]) + 32) >> 6;
            c = c + 1;
        }
        t = t + 1;
    }

    int dir[4];
    int len = 0;
    c = 0;
    while (c < 4) {
        dir[c] = now.e1[c] - now.e0[c];
        len = len + (dir[c] * dir[c]);
        c = c + 1;
    }

    now.err = 0;
    int i = 0;
    while (i < 16) {
        int mid = 0;
        if (len > 0) {
            int dot = 0;
            c = 0;
            while (c < 4) {
                dot = dot + (((int)px[i][c] - now.e0[c]) * dir[c]);
                c = c + 1;
            }
            mid = (int)((((float)dot / (float)len) * 15.0f) + 0.5f);
        }

        int from = mid - 1;
        int to = mid + 1;
        from = from < 0 ? 0 : (from > 15 ? 15 : from);
        to = to < 0 ? 0 : (to > 15 ? 15 : to);
        int least = 1 << 30;
        t = from;
        while (t <= to) {
            int e = 0;
            c = 0;
            while (c < 4) {
                int d = (int)px[i][c] - step[t][c];
                e = e + (d * d);
                c = c + 1;
            }
            if (e < least) {
                least = e;
                now.idx[i] = t;
            }
            t = t + 1;
        }

        now.err = now.err + least;
        i = i + 1;
    }

    if (now.err < best->err) {
        *best = now;
    }
}

/* The ends that fit the steps of `line` best, by least squares. 0 when every texel has one step. */
static int refit(const uint8_t px[16][4], const line6 *line, float a[4], float b[4])
{
    float aa = 0.0f;
    float ab = 0.0f;
    float bb = 0.0f;
    float pa[4] = {0.0f, 0.0f, 0.0f, 0.0f};
    float pb[4] = {0.0f, 0.0f, 0.0f, 0.0f};
    int i = 0;

    while (i < 16) {
        float w = (float)k_w4[line->idx[i]] / 64.0f;
        float v = 1.0f - w;
        aa = aa + (v * v);
        ab = ab + (v * w);
        bb = bb + (w * w);
        int c = 0;
        while (c < 4) {
            pa[c] = pa[c] + (v * (float)px[i][c]);
            pb[c] = pb[c] + (w * (float)px[i][c]);
            c = c + 1;
        }
        i = i + 1;
    }

    float det = (aa * bb) - (ab * ab);
    if (det < 0.0001f) {
        return 0;
    }

    int c = 0;
    while (c < 4) {
        a[c] = ((pa[c] * bb) - (pb[c] * ab)) / det;
        b[c] = ((pb[c] * aa) - (pa[c] * ab)) / det;
        c = c + 1;
    }

    return 1;
}

/* The two ends of the block along the way it spreads most. */
static void spread(const uint8_t px[16][4], float a[4], float b[4])
{
    float mean[4] = {0.0f, 0.0f, 0.0f, 0.0f};
    int i = 0;
    int c = 0;

    while (i < 16) {
        c = 0;
        while (c < 4) {
            mean[c] = mean[c] + ((float)px[i][c] / 16.0f);
            c = c + 1;
        }
        i = i + 1;
    }

    float cov[4][4];
    memset(cov, 0, sizeof(cov));
    i = 0;
    while (i < 16) {
        c = 0;
        while (c < 4) {
            int k = 0;
            while (k < 4) {
                cov[c][k] = cov[c][k] + (((float)px[i][c] - mean[c]) * ((float)px[i][k] - mean[k]));
                k = k + 1;
            }
            c = c + 1;
        }
        i = i + 1;
    }

    /* the row of the widest channel is never square to the longest way */
    int wide = 0;
    c = 1;
    while (c < 4) {
        if (cov[c][c] > cov[wide][wide]) {
            wide = c;
        }
        c = c + 1;
    }

    float dir[4] = {cov[wide][0], cov[wide][1], cov[wide][2], cov[wide][3]};
    int round = 0;
    while (round < 6) {
        float next[4];
        float most = 0.0f;
        c = 0;
        while (c < 4) {
            next[c] = (cov[c][0] * dir[0]) + (cov[c][1] * dir[1]) + (cov[c][2] * dir[2]) + (cov[c][3] * dir[3]);
            float size = next[c] < 0.0f ? -next[c] : next[c];
            most = size > most ? size : most;
            c = c + 1;
        }
        if (most <= 0.0f) {
            break;
        }
        c = 0;
        while (c < 4) {
            dir[c] = next[c] / most;
            c = c + 1;
        }
        round = round + 1;
    }

    float len = (dir[0] * dir[0]) + (dir[1] * dir[1]) + (dir[2] * dir[2]) + (dir[3] * dir[3]);
    float low = 0.0f;
    float high = 0.0f;
    if (len > 0.0f) {
        i = 0;
        while (i < 16) {
            float t = 0.0f;
            c = 0;
            while (c < 4) {
                t = t + (((float)px[i][c] - mean[c]) * dir[c]);
                c = c + 1;
            }
            t = t / len;
            low = t < low ? t : low;
            high = t > high ? t : high;
            i = i + 1;
        }
    }

    c = 0;
    while (c < 4) {
        a[c] = mean[c] + (dir[c] * low);
        b[c] = mean[c] + (dir[c] * high);
        c = c + 1;
    }
}

static void bc7_mode6(const uint8_t px[16][4], uint8_t *out)
{
    int i = 0;
    float a[4];
    float b[4];
    line6 best;
    best.err = 1 << 30;
    spread(px, a, b);
    try_line(px, a, b, &best);

    while (i < 3 && best.err > 0) {
        int was = best.err;
        if (!refit(px, &best, a, b)) {
            break;
        }
        try_line(px, a, b, &best);
        if (best.err >= was) {
            break;
        }
        i = i + 1;
    }

    /* the first texel's top bit is not stored, so its step has to lie in the lower half */
    if (best.idx[0] >= 8) {
        int c = 0;
        while (c < 4) {
            int swap = best.e0[c];
            best.e0[c] = best.e1[c];
            best.e1[c] = swap;
            c = c + 1;
        }
        i = 0;
        while (i < 16) {
            best.idx[i] = 15 - best.idx[i];
            i = i + 1;
        }
    }

    memset(out, 0, 16);
    put_bits(out, 0, 7, 0x40);

    int c = 0;

    while (c < 4) {
        put_bits(out, 7 + (c * 14), 7, ((uint32_t)best.e0[c] >> 1) & 127u);
        put_bits(out, 14 + (c * 14), 7, ((uint32_t)best.e1[c] >> 1) & 127u);
        c = c + 1;
    }

    put_bits(out, 63, 1, (uint32_t)best.e0[0] & 1u);
    put_bits(out, 64, 1, (uint32_t)best.e1[0] & 1u);
    put_bits(out, 65, 3, (uint32_t)best.idx[0] & 7u);

    i = 1;

    while (i < 16) {
        put_bits(out, 68 + ((i - 1) * 4), 4, (uint32_t)best.idx[i]);
        i = i + 1;
    }
}

/*
 * BC4: two ends of eight bits and six steps between them, eight bytes. The ends are drawn in as long
 * as that fits the values better.
 */
static void bc4_block(const float v[16], uint8_t out[8])
{
    float low = v[0];
    float high = v[0];
    int i = 1;

    while (i < 16) {
        low = v[i] < low ? v[i] : low;
        high = v[i] > high ? v[i] : high;
        i = i + 1;
    }

    int e0 = 0;
    int e1 = 0;
    int idx[16] = {0};
    float least = 1e30f;
    int round = 0;

    while (round < 4) {
        int a = (int)(high + 0.5f);
        int b = (int)(low + 0.5f);
        a = a < 0 ? 0 : (a > 255 ? 255 : a);
        b = b < 0 ? 0 : (b > 255 ? 255 : b);
        if (a == b) {
            /* the order of the ends picks this way of stepping, so they may not be equal */
            a = a < 255 ? a + 1 : a;
            b = a - 1;
        }

        int step[16];
        float err = 0.0f;
        float ww = 0.0f;
        float wu = 0.0f;
        float uu = 0.0f;
        float vw = 0.0f;
        float vu = 0.0f;
        i = 0;
        while (i < 16) {
            int t = (int)(((((float)a - v[i]) / (float)(a - b)) * 7.0f) + 0.5f);
            t = t < 0 ? 0 : (t > 7 ? 7 : t);
            step[i] = t;
            float u = (float)t / 7.0f;
            float w = 1.0f - u;
            float d = (((float)a * w) + ((float)b * u)) - v[i];
            err = err + (d * d);
            ww = ww + (w * w);
            wu = wu + (w * u);
            uu = uu + (u * u);
            vw = vw + (v[i] * w);
            vu = vu + (v[i] * u);
            i = i + 1;
        }

        if (err >= least) {
            break;
        }

        least = err;
        e0 = a;
        e1 = b;
        memcpy(idx, step, sizeof(idx));
        float det = (ww * uu) - (wu * wu);
        if (det < 0.0001f) {
            break;
        }

        high = ((vw * uu) - (vu * wu)) / det;
        low = ((vu * ww) - (vw * wu)) / det;
        if (high < low) {
            break;
        }
        round = round + 1;
    }

    memset(out, 0, 8);
    out[0] = (uint8_t)e0;
    out[1] = (uint8_t)e1;
    i = 0;

    while (i < 16) {
        /* 0 and 1 are the ends, 2 to 7 the steps from the first to the second */
        int code = idx[i] == 0 ? 0 : (idx[i] == 7 ? 1 : idx[i] + 1);
        put_bits(out, 16 + (i * 3), 3, (uint32_t)code);
        i = i + 1;
    }
}

static void bc4_red(const uint8_t px[16][4], uint8_t *out)
{
    float v[16];
    int i = 0;

    while (i < 16) {
        v[i] = (float)px[i][0];
        i = i + 1;
    }

    bc4_block(v, out);
}

static void bc5_normal(const uint8_t px[16][4], uint8_t *out)
{
    float x[16];
    float y[16];
    int i = 0;

    while (i < 16) {
        float nx = ((float)px[i][0] / 127.5f) - 1.0f;
        float ny = ((float)px[i][1] / 127.5f) - 1.0f;
        float nz = ((float)px[i][2] / 127.5f) - 1.0f;
        float len = sqrtf((nx * nx) + (ny * ny) + (nz * nz));
        if (len > 0.001f) {
            nx = nx / len;
            ny = ny / len;
        }

        x[i] = (nx + 1.0f) * 127.5f;
        y[i] = (ny + 1.0f) * 127.5f;
        i = i + 1;
    }

    bc4_block(x, out);
    bc4_block(y, out + 8);
}

static void astc_void_extent(const uint8_t px[16][4], uint8_t *out)
{
    int r = 0;
    int g = 0;
    int b = 0;
    int a = 0;
    int i = 0;

    while (i < 16) {
        r = r + (int)px[i][0];
        g = g + (int)px[i][1];
        b = b + (int)px[i][2];
        a = a + (int)px[i][3];
        i = i + 1;
    }

    memset(out, 0, 16);
    put_bits(out, 0, 9, 0x1FCu);
    put_bits(out, 9, 1, 0);
    put_bits(out, 10, 2, 3u);
    put_bits(out, 12, 13, 0x1FFFu);
    put_bits(out, 25, 13, 0x1FFFu);
    put_bits(out, 38, 13, 0x1FFFu);
    put_bits(out, 51, 13, 0x1FFFu);
    put_bits(out, 64, 16, ((uint32_t)(r / 16) << 8));
    put_bits(out, 80, 16, ((uint32_t)(g / 16) << 8));
    put_bits(out, 96, 16, ((uint32_t)(b / 16) << 8));
    put_bits(out, 112, 16, ((uint32_t)(a / 16) << 8));
}

typedef void (*block_coder)(const uint8_t px[16][4], uint8_t *out);

typedef struct
{
    const uint8_t *rgba;
    int32_t w;
    int32_t h;
    uint8_t *dst;
    block_coder code;
    int32_t size;
    int32_t from;
    int32_t to;
} block_rows;

static void *encode_rows(void *arg)
{
    const block_rows *job = (const block_rows *)arg;
    int32_t bw = (job->w + 3) / 4;
    int32_t row = job->from;

    while (row < job->to) {
        int32_t col = 0;

        while (col < bw) {
            uint8_t px[16][4];
            uint8_t *out = job->dst + ((size_t)((row * bw) + col) * (size_t)job->size);
            sample_block(job->rgba, job->w, job->h, col * 4, row * 4, px);
            job->code(px, out);

            col = col + 1;
        }

        row = row + 1;
    }

    return NULL;
}

static int32_t encode_blocks(
    const uint8_t *rgba,
    int32_t w,
    int32_t h,
    uint8_t *dst,
    int32_t dst_cap,
    block_coder code,
    int32_t size
)
{
    if (rgba == NULL || dst == NULL || w <= 0 || h <= 0) {
        return 0;
    }

    int32_t bw = (w + 3) / 4;
    int32_t bh = (h + 3) / 4;
    int32_t need = bw * bh * size;
    if (need > dst_cap) {
        return 0;
    }

    block_rows all = {rgba, w, h, dst, code, size, 0, bh};
#if !defined(_WIN32)
    if (bw * bh >= THREAD_BLOCKS) {
        pthread_t thread[THREADS];
        block_rows part[THREADS];
        int started[THREADS];
        int i = 0;

        while (i < THREADS) {
            part[i] = all;
            part[i].from = (bh * i) / THREADS;
            part[i].to = (bh * (i + 1)) / THREADS;
            started[i] = pthread_create(&thread[i], NULL, encode_rows, &part[i]) == 0;
            if (!started[i]) {
                encode_rows(&part[i]);
            }
            i = i + 1;
        }

        i = 0;
        while (i < THREADS) {
            if (started[i]) {
                pthread_join(thread[i], NULL);
            }
            i = i + 1;
        }

        return need;
    }
#endif
    encode_rows(&all);
    return need;
}

int32_t visu_compress_bc7(
    const uint8_t *rgba,
    int32_t w,
    int32_t h,
    uint8_t *dst,
    int32_t dst_cap
)
{
    return encode_blocks(rgba, w, h, dst, dst_cap, bc7_mode6, 16);
}

int32_t visu_compress_bc4(
    const uint8_t *rgba,
    int32_t w,
    int32_t h,
    uint8_t *dst,
    int32_t dst_cap
)
{
    return encode_blocks(rgba, w, h, dst, dst_cap, bc4_red, 8);
}

int32_t visu_compress_normal(
    const uint8_t *rgba,
    int32_t w,
    int32_t h,
    uint8_t *dst,
    int32_t dst_cap
)
{
    return encode_blocks(rgba, w, h, dst, dst_cap, bc5_normal, 16);
}

int32_t visu_compress_astc4x4(
    const uint8_t *rgba,
    int32_t w,
    int32_t h,
    uint8_t *dst,
    int32_t dst_cap
)
{
    return encode_blocks(rgba, w, h, dst, dst_cap, astc_void_extent, 16);
}
