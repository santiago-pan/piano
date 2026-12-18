// Real-time sample-playback engine for the piano.
//
// Threading model: exactly one "control" thread (the main thread) calls the
// pe_set_sample / pe_note_* / pe_pedal / pe_* event functions; exactly one
// audio thread calls pe_render. Events travel through a lock-free
// single-producer/single-consumer queue, so pe_render never blocks or allocates.
#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct pe_engine pe_engine;

#define PE_MAX_SAMPLES 8192

pe_engine *pe_create(double outputSampleRate);
void pe_destroy(pe_engine *engine);

/// Registers non-interleaved sample data under `index`. The memory must stay
/// alive for the lifetime of the engine. Call before posting events that use it.
int pe_set_sample(pe_engine *engine, int index, const float *left, const float *right, int64_t frames);

/// Starts a string sound. `rate` is the playback-speed ratio (pitch + sample-rate
/// conversion). `damperSeconds` is the time to fall 60 dB once the damper lands;
/// pass 0 for undamped (top-octave) strings that ring until the sample ends.
int pe_note_on(pe_engine *engine, int note, int sample, float rate, float gain, float damperSeconds);
/// Key released: the damper falls unless the sustain pedal is down.
int pe_note_off(pe_engine *engine, int note);
/// Plays a sample once to its end (release noises, pedal mechanics).
int pe_oneshot(pe_engine *engine, int sample, float rate, float gain);
int pe_pedal(pe_engine *engine, int down);
/// Silences everything quickly (panic / focus loss).
int pe_all_off(pe_engine *engine);
int pe_set_master(pe_engine *engine, float gain);
/// Tells the engine the output device's sample rate changed.
int pe_set_output_rate(pe_engine *engine, double rate);

/// Renders `frames` frames, overwriting both buffers.
void pe_render(pe_engine *engine, float *left, float *right, int frames);

/// Voices currently sounding (approximate, for display).
int pe_active_voices(const pe_engine *engine);

#ifdef __cplusplus
}
#endif
