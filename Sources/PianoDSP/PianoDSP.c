#include "PianoDSP.h"

#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#define MAX_VOICES 256
#define QUEUE_SIZE 4096 /* power of two */

/* A released note fades by 60 dB in this long when it is restruck while still
   sounding, and when a voice is cut by "all off". */
#define RESTRIKE_T60 0.35f
#define PANIC_T60 0.05f
/* A voice is freed once its envelope is this quiet (-80 dB). */
#define SILENCE 1e-4f

enum { EV_ON = 1, EV_OFF, EV_SHOT, EV_PEDAL, EV_ALL_OFF, EV_MASTER, EV_RATE };

typedef struct {
    int32_t type;
    int32_t note;
    int32_t sample;
    float rate;
    float gain;
    float param;
} event_t;

enum { VS_FREE = 0, VS_HELD, VS_SUSTAINED, VS_RELEASE, VS_SHOT };

typedef struct {
    int32_t state;
    int32_t note;
    int32_t sample;
    double pos;
    double rate;
    float gain;
    float env;
    float coef;       /* per-frame envelope multiplier while releasing */
    float damperCoef; /* coef to use when the damper lands; 1 = undamped */
    uint64_t serial;
} voice_t;

typedef struct {
    const float *l;
    const float *r;
    int64_t frames;
} sample_t;

struct pe_engine {
    double sr;
    sample_t samples[PE_MAX_SAMPLES];
    voice_t voices[MAX_VOICES];
    event_t queue[QUEUE_SIZE];
    _Atomic uint32_t head; /* written by producer */
    _Atomic uint32_t tail; /* written by consumer */
    int pedal;
    float master;
    float masterTarget;
    uint64_t serial;
    _Atomic int active;
};

static float t60_coef(double sr, float seconds) {
    if (seconds <= 0.0f) return 1.0f;
    return powf(10.0f, -3.0f / (float)(seconds * sr));
}

pe_engine *pe_create(double outputSampleRate) {
    pe_engine *e = calloc(1, sizeof(pe_engine));
    if (!e) return NULL;
    e->sr = outputSampleRate > 0 ? outputSampleRate : 48000.0;
    e->master = e->masterTarget = 1.0f;
    atomic_init(&e->head, 0);
    atomic_init(&e->tail, 0);
    atomic_init(&e->active, 0);
    return e;
}

void pe_destroy(pe_engine *e) { free(e); }

int pe_set_sample(pe_engine *e, int index, const float *left, const float *right, int64_t frames) {
    if (!e || index < 0 || index >= PE_MAX_SAMPLES || !left) return 0;
    e->samples[index].l = left;
    e->samples[index].r = right ? right : left;
    e->samples[index].frames = frames;
    return 1;
}

static int push(pe_engine *e, event_t ev) {
    uint32_t head = atomic_load_explicit(&e->head, memory_order_relaxed);
    uint32_t tail = atomic_load_explicit(&e->tail, memory_order_acquire);
    if (head - tail >= QUEUE_SIZE) return 0; /* full: drop */
    e->queue[head & (QUEUE_SIZE - 1)] = ev;
    atomic_store_explicit(&e->head, head + 1, memory_order_release);
    return 1;
}

int pe_note_on(pe_engine *e, int note, int sample, float rate, float gain, float damperSeconds) {
    event_t ev = {EV_ON, note, sample, rate, gain, damperSeconds};
    return push(e, ev);
}
int pe_note_off(pe_engine *e, int note) {
    event_t ev = {EV_OFF, note, 0, 0, 0, 0};
    return push(e, ev);
}
int pe_oneshot(pe_engine *e, int sample, float rate, float gain) {
    event_t ev = {EV_SHOT, -1, sample, rate, gain, 0};
    return push(e, ev);
}
int pe_pedal(pe_engine *e, int down) {
    event_t ev = {EV_PEDAL, 0, 0, 0, 0, (float)(down != 0)};
    return push(e, ev);
}
int pe_all_off(pe_engine *e) {
    event_t ev = {EV_ALL_OFF, 0, 0, 0, 0, 0};
    return push(e, ev);
}
int pe_set_master(pe_engine *e, float gain) {
    event_t ev = {EV_MASTER, 0, 0, 0, 0, gain};
    return push(e, ev);
}

int pe_set_output_rate(pe_engine *e, double rate) {
    event_t ev = {EV_RATE, 0, 0, 0, 0, (float)rate};
    return push(e, ev);
}

int pe_active_voices(const pe_engine *e) {
    return atomic_load_explicit(&((pe_engine *)e)->active, memory_order_relaxed);
}

/* ---- audio thread ---- */

static voice_t *allocate_voice(pe_engine *e) {
    voice_t *best = NULL;
    int bestRank = 99;
    for (int i = 0; i < MAX_VOICES; i++) {
        voice_t *v = &e->voices[i];
        if (v->state == VS_FREE) return v;
        /* Prefer stealing releasing voices, then one-shots, then the oldest. */
        int rank = v->state == VS_RELEASE ? 0 : v->state == VS_SHOT ? 1 : v->state == VS_SUSTAINED ? 2 : 3;
        if (rank < bestRank || (rank == bestRank && v->serial < best->serial)) {
            best = v;
            bestRank = rank;
        }
    }
    return best;
}

static void start_release(voice_t *v, float coef) {
    if (coef >= 1.0f) {
        /* Undamped string: keeps ringing until the recording ends. */
        v->state = VS_SHOT;
        return;
    }
    v->state = VS_RELEASE;
    /* Never make an already faster fade slower. */
    if (v->coef >= 1.0f || coef < v->coef) v->coef = coef;
}

static void handle(pe_engine *e, const event_t *ev) {
    switch (ev->type) {
    case EV_ON: {
        if (ev->sample < 0 || ev->sample >= PE_MAX_SAMPLES || !e->samples[ev->sample].l) break;
        float restrike = t60_coef(e->sr, RESTRIKE_T60);
        for (int i = 0; i < MAX_VOICES; i++) {
            voice_t *v = &e->voices[i];
            if (v->note == ev->note && (v->state == VS_HELD || v->state == VS_SUSTAINED ||
                                        (v->state == VS_SHOT && v->note >= 0))) {
                v->state = VS_RELEASE;
                if (v->coef >= 1.0f || restrike < v->coef) v->coef = restrike;
            }
        }
        voice_t *v = allocate_voice(e);
        v->state = VS_HELD;
        v->note = ev->note;
        v->sample = ev->sample;
        v->pos = 0.0;
        v->rate = ev->rate;
        v->gain = ev->gain;
        v->env = 1.0f;
        v->coef = 1.0f;
        v->damperCoef = t60_coef(e->sr, ev->param);
        v->serial = ++e->serial;
        break;
    }
    case EV_OFF:
        for (int i = 0; i < MAX_VOICES; i++) {
            voice_t *v = &e->voices[i];
            if (v->state != VS_HELD || v->note != ev->note) continue;
            if (e->pedal) v->state = VS_SUSTAINED;
            else start_release(v, v->damperCoef);
        }
        break;
    case EV_SHOT: {
        if (ev->sample < 0 || ev->sample >= PE_MAX_SAMPLES || !e->samples[ev->sample].l) break;
        voice_t *v = allocate_voice(e);
        v->state = VS_SHOT;
        v->note = -1;
        v->sample = ev->sample;
        v->pos = 0.0;
        v->rate = ev->rate;
        v->gain = ev->gain;
        v->env = 1.0f;
        v->coef = 1.0f;
        v->damperCoef = 1.0f;
        v->serial = ++e->serial;
        break;
    }
    case EV_PEDAL:
        e->pedal = ev->param > 0.5f;
        if (!e->pedal) {
            for (int i = 0; i < MAX_VOICES; i++) {
                voice_t *v = &e->voices[i];
                if (v->state == VS_SUSTAINED) start_release(v, v->damperCoef);
            }
        }
        break;
    case EV_ALL_OFF: {
        float c = t60_coef(e->sr, PANIC_T60);
        e->pedal = 0;
        for (int i = 0; i < MAX_VOICES; i++) {
            voice_t *v = &e->voices[i];
            if (v->state == VS_FREE) continue;
            v->state = VS_RELEASE;
            if (v->coef >= 1.0f || c < v->coef) v->coef = c;
        }
        break;
    }
    case EV_MASTER:
        e->masterTarget = ev->param;
        break;
    case EV_RATE:
        if (ev->param > 0) e->sr = ev->param;
        break;
    }
}

/* 4-point, 3rd-order Hermite interpolation. */
static inline float hermite(float xm1, float x0, float x1, float x2, float t) {
    float c1 = 0.5f * (x1 - xm1);
    float c2 = xm1 - 2.5f * x0 + 2.0f * x1 - 0.5f * x2;
    float c3 = 0.5f * (x2 - xm1) + 1.5f * (x0 - x1);
    return ((c3 * t + c2) * t + c1) * t + x0;
}

void pe_render(pe_engine *e, float *left, float *right, int frames) {
    memset(left, 0, sizeof(float) * (size_t)frames);
    memset(right, 0, sizeof(float) * (size_t)frames);

    uint32_t tail = atomic_load_explicit(&e->tail, memory_order_relaxed);
    uint32_t head = atomic_load_explicit(&e->head, memory_order_acquire);
    while (tail != head) {
        handle(e, &e->queue[tail & (QUEUE_SIZE - 1)]);
        tail++;
    }
    atomic_store_explicit(&e->tail, tail, memory_order_release);

    int active = 0;
    for (int vi = 0; vi < MAX_VOICES; vi++) {
        voice_t *v = &e->voices[vi];
        if (v->state == VS_FREE) continue;
        const sample_t *s = &e->samples[v->sample];
        const float *sl = s->l, *sr = s->r;
        const int64_t last = s->frames - 3;
        double pos = v->pos;
        const double rate = v->rate;
        const float gain = v->gain;
        float env = v->env;
        const float coef = (v->state == VS_RELEASE) ? v->coef : 1.0f;
        int finished = 0;

        for (int i = 0; i < frames; i++) {
            int64_t ip = (int64_t)pos;
            if (ip >= last) { finished = 1; break; }
            float t = (float)(pos - (double)ip);
            int64_t im1 = ip > 0 ? ip - 1 : 0;
            float g = gain * env;
            left[i] += g * hermite(sl[im1], sl[ip], sl[ip + 1], sl[ip + 2], t);
            right[i] += g * hermite(sr[im1], sr[ip], sr[ip + 1], sr[ip + 2], t);
            env *= coef;
            pos += rate;
        }
        v->pos = pos;
        v->env = env;
        if (finished || env < SILENCE) v->state = VS_FREE;
        else active++;
    }
    atomic_store_explicit(&e->active, active, memory_order_relaxed);

    /* Master gain, ramped across the block to avoid zipper noise. */
    float m0 = e->master, m1 = e->masterTarget;
    float step = (m1 - m0) / (float)(frames > 0 ? frames : 1);
    for (int i = 0; i < frames; i++) {
        float m = m0 + step * (float)i;
        left[i] *= m;
        right[i] *= m;
    }
    e->master = m1;
}
