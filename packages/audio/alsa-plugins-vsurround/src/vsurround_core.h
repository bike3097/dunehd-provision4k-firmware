/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * [R269] Lightweight virtual surround DSP core for TV stereo speakers.
 *
 * The processing is deliberately stereo-in/stereo-out and state-light:
 *   1. Mid/side split: center (mid) is kept untouched, so dialog stays anchored.
 *   2. Side low frequencies below bass_mono_hz are removed from the side path
 *      (keeps bass centered on closely spaced TV speakers).
 *   3. Two first-order all-pass sections and a dual-tap decorrelation delay
 *      (full delay + half delay) rotate/spread the side signal, giving an
 *      enveloping surround impression without a synthetic reverb tail.
 *      [R279] The delay buffer supports up to 30 ms so early lateral
 *      reflections are long enough to be clearly perceived on TV speakers.
 *   4. A smooth soft limiter protects TV speakers and avoids PCM clipping.
 *
 * This is a psychoacoustic stereo-widening/ambience prototype, not a true
 * multichannel or HRTF renderer. It cannot make a 2-channel TV play real rear
 * channels, but it can noticeably widen the soundstage for PCM 2.0 content.
 */
#ifndef VSURROUND_CORE_H
#define VSURROUND_CORE_H

#include <stddef.h>
#include <stdint.h>

/* 192 kHz * 30 ms = 5760 samples; keep headroom for rounding. */
#define VSURROUND_DELAY_MAX 6144
#define VSURROUND_DELAY_MAX_MS 30.0f

typedef struct {
    int enable;
    float width;
    float ambience;
    float bass_mono_hz;
    float decor_delay_ms;
    float gain;
} vsurround_params_t;

typedef struct {
    uint32_t rate;
    vsurround_params_t params;
    float lp_alpha;
    float ap1_coef;
    float ap2_coef;
    float lp_state;
    float lp2_state;
    float ap1_x1;
    float ap1_y1;
    float ap2_x1;
    float ap2_y1;
    float delay[VSURROUND_DELAY_MAX];
    uint32_t delay_len;
    uint32_t delay_pos;
} vsurround_state_t;

void vsurround_params_default(vsurround_params_t *params);
const char *vsurround_config_path(void);
int vsurround_params_load(vsurround_params_t *params, const char *path);
int vsurround_init(vsurround_state_t *state, uint32_t rate,
                   const vsurround_params_t *params);
void vsurround_reset(vsurround_state_t *state);
void vsurround_process(vsurround_state_t *state, float *left, float *right,
                       size_t frames);

#endif /* VSURROUND_CORE_H */