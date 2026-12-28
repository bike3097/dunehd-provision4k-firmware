/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * [R269] Lightweight virtual surround DSP core.
 */
#include "vsurround_core.h"

#include <ctype.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

#ifndef M_PI
#define M_PI 3.14159265358979323846f
#endif

static float clampf(float v, float lo, float hi)
{
    if (v < lo)
        return lo;
    if (v > hi)
        return hi;
    return v;
}

void vsurround_params_default(vsurround_params_t *params)
{
    if (!params)
        return;
    /* Conservative defaults tuned for a 32-inch TV with closely spaced
     * bottom/rear stereo speakers: moderate widening, little delay. */
    params->enable = 0;
    params->width = 1.45f;
    params->ambience = 0.30f;
    params->bass_mono_hz = 180.0f;
    params->decor_delay_ms = 0.35f;
    params->gain = 0.95f;
}

const char *vsurround_config_path(void)
{
    const char *env = getenv("VSURROUND_CONF");
    if (env && env[0])
        return env;
    return "/storage/.config/vsurround.conf";
}

static char *trim(char *s)
{
    char *end;

    while (*s && isspace((unsigned char)*s))
        s++;
    end = s + strlen(s);
    while (end > s && isspace((unsigned char)end[-1]))
        *--end = '\0';
    return s;
}

static int parse_float(const char *v, float *out)
{
    char *end = NULL;
    float x;

    if (!v || !out)
        return -1;
    x = strtof(v, &end);
    if (end == v || !end || *end != '\0' || !isfinite(x))
        return -1;
    *out = x;
    return 0;
}

static int parse_bool(const char *v)
{
    if (!strcasecmp(v, "1") || !strcasecmp(v, "on") ||
        !strcasecmp(v, "true") || !strcasecmp(v, "yes"))
        return 1;
    if (!strcasecmp(v, "0") || !strcasecmp(v, "off") ||
        !strcasecmp(v, "false") || !strcasecmp(v, "no"))
        return 0;
    return -1;
}

int vsurround_params_load(vsurround_params_t *params, const char *path)
{
    FILE *fp;
    char line[256];

    if (!params)
        return -1;
    vsurround_params_default(params);
    if (!path || !path[0])
        path = vsurround_config_path();
    fp = fopen(path, "r");
    if (!fp)
        return 0; /* missing config => defaults (disabled) */

    while (fgets(line, sizeof(line), fp)) {
        char *p = line;
        char *key;
        char *val;
        char *eq;
        char *hash;

        hash = strchr(p, '#');
        if (hash)
            *hash = '\0';
        p = trim(p);
        if (!*p)
            continue;
        eq = strchr(p, '=');
        if (!eq)
            continue;
        *eq = '\0';
        key = trim(p);
        val = trim(eq + 1);
        if (!*key || !*val)
            continue;

        if (!strcasecmp(key, "enable")) {
            int b = parse_bool(val);
            if (b >= 0)
                params->enable = b;
        } else if (!strcasecmp(key, "width") ||
                   !strcasecmp(key, "ambience") ||
                   !strcasecmp(key, "bass_mono_hz") ||
                   !strcasecmp(key, "decor_delay_ms") ||
                   !strcasecmp(key, "gain")) {
            float x;
            if (parse_float(val, &x) < 0)
                continue;
            if (!strcasecmp(key, "width"))
                params->width = clampf(x, 0.50f, 2.00f);
            else if (!strcasecmp(key, "ambience"))
                params->ambience = clampf(x, 0.0f, 1.0f);
            else if (!strcasecmp(key, "bass_mono_hz"))
                params->bass_mono_hz = clampf(x, 60.0f, 400.0f);
            else if (!strcasecmp(key, "decor_delay_ms"))
                params->decor_delay_ms = clampf(x, 0.0f, 1.5f);
            else if (!strcasecmp(key, "gain"))
                params->gain = clampf(x, 0.50f, 1.00f);
        }
    }
    fclose(fp);
    return 0;
}

static float allpass_coef(float fc, uint32_t rate)
{
    float w;

    if (rate == 0)
        rate = 48000;
    w = tanf((float)M_PI * fc / (float)rate);
    return (w - 1.0f) / (w + 1.0f);
}

int vsurround_init(vsurround_state_t *state, uint32_t rate,
                   const vsurround_params_t *params)
{
    float delay_samples;

    if (!state || !params || rate < 8000 || rate > 192000)
        return -1;
    memset(state, 0, sizeof(*state));
    state->rate = rate;
    state->params = *params;
    state->params.width = clampf(state->params.width, 0.50f, 2.00f);
    state->params.ambience = clampf(state->params.ambience, 0.0f, 1.0f);
    state->params.bass_mono_hz = clampf(state->params.bass_mono_hz, 60.0f, 400.0f);
    state->params.decor_delay_ms = clampf(state->params.decor_delay_ms, 0.0f, 1.5f);
    state->params.gain = clampf(state->params.gain, 0.50f, 1.00f);

    state->lp_alpha = 1.0f - expf(-2.0f * (float)M_PI *
                                  state->params.bass_mono_hz / (float)rate);
    /* Fixed all-pass rotation points in the mid/high band; low bass is
     * already removed from the side path. */
    state->ap1_coef = allpass_coef(450.0f, rate);
    state->ap2_coef = allpass_coef(1800.0f, rate);

    delay_samples = state->params.decor_delay_ms * (float)rate / 1000.0f;
    if (delay_samples >= (float)(VSURROUND_DELAY_MAX - 1))
        delay_samples = (float)(VSURROUND_DELAY_MAX - 1);
    state->delay_len = (uint32_t)(delay_samples + 0.5f);
    state->delay_pos = 0;
    return 0;
}

void vsurround_reset(vsurround_state_t *state)
{
    if (!state)
        return;
    state->lp_state = 0.0f;
    state->lp2_state = 0.0f;
    state->ap1_x1 = 0.0f;
    state->ap1_y1 = 0.0f;
    state->ap2_x1 = 0.0f;
    state->ap2_y1 = 0.0f;
    memset(state->delay, 0, sizeof(state->delay));
    state->delay_pos = 0;
}

static float soft_limit(float x)
{
    const float threshold = 0.92f;
    const float range = 1.0f - threshold;
    float a = fabsf(x);

    if (a <= threshold)
        return x;
    {
        float over = (a - threshold) / range;
        float y = threshold + range *
                  (1.0f - 1.0f / (1.0f + over + 0.5f * over * over));
        return x < 0.0f ? -y : y;
    }
}

void vsurround_process(vsurround_state_t *state, float *left, float *right,
                       size_t frames)
{
    const vsurround_params_t *p;
    size_t i;

    if (!state || !left || !right || !state->params.enable)
        return;
    p = &state->params;
    for (i = 0; i < frames; i++) {
        float l = left[i];
        float r = right[i];
        float mid = 0.5f * (l + r);
        float side = 0.5f * (l - r);
        float lp;
        float hp1;
        float shp;
        float ap1;
        float ap2;
        float delayed;

        /* Bass management: strip low frequencies from the side channel so
         * low notes stay centered instead of making the TV cabinet rattle. */
        state->lp_state += state->lp_alpha * (side - state->lp_state);
        if (fabsf(state->lp_state) < 1.0e-12f)
            state->lp_state = 0.0f;
        lp = state->lp_state;
        hp1 = side - lp;
        /* Second cascaded high-pass section: 12 dB/oct bass-mono slope so
         * anti-phase low bass does not leak back into the side path. */
        state->lp2_state += state->lp_alpha * (hp1 - state->lp2_state);
        if (fabsf(state->lp2_state) < 1.0e-12f)
            state->lp2_state = 0.0f;
        shp = hp1 - state->lp2_state;

        /* Two all-pass sections decorrelate the side signal without changing
         * its magnitude response; this widens the image without EQ tilt. */
        ap1 = state->ap1_coef * shp + state->ap1_x1 -
              state->ap1_coef * state->ap1_y1;
        state->ap1_x1 = shp;
        state->ap1_y1 = ap1;
        ap2 = state->ap2_coef * ap1 + state->ap2_x1 -
              state->ap2_coef * state->ap2_y1;
        state->ap2_x1 = ap1;
        state->ap2_y1 = ap2;

        /* Short side-only delay adds spatial diffusion. It never leaks into
         * the mid signal, so mono/dialog content is not smeared. */
        if (state->delay_len > 0) {
            delayed = state->delay[state->delay_pos];
            state->delay[state->delay_pos] = shp;
            state->delay_pos++;
            if (state->delay_pos >= state->delay_len)
                state->delay_pos = 0;
        } else {
            delayed = shp;
        }

        side = p->width * ap2 + p->ambience * delayed;
        l = (mid + side) * p->gain;
        r = (mid - side) * p->gain;
        left[i] = soft_limit(l);
        right[i] = soft_limit(r);
    }
}