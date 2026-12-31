/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * [R269] Host-side unit tests for vsurround core (no device required).
 */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "vsurround_core.h"

static int failures;

#define CHECK(cond, msg)                                                       \
    do {                                                                       \
        if (!(cond)) {                                                         \
            fprintf(stderr, "FAIL: %s (line %d)\n", msg, __LINE__);            \
            failures++;                                                        \
        }                                                                      \
    } while (0)

static void make_params(vsurround_params_t *p, int enable, float width,
                        float ambience, float bass, float delay, float gain)
{
    p->enable = enable;
    p->width = width;
    p->ambience = ambience;
    p->bass_mono_hz = bass;
    p->decor_delay_ms = delay;
    p->gain = gain;
}

static void test_config(void)
{
    const char *path = "/tmp/vsurround_test.conf";
    FILE *fp;
    vsurround_params_t p;

    vsurround_params_default(&p);
    CHECK(p.enable == 0, "default disabled");
    CHECK(fabsf(p.width - 2.00f) < 1e-5f, "default width 2.00");
    CHECK(fabsf(p.ambience - 0.70f) < 1e-5f, "default ambience 0.70");
    CHECK(fabsf(p.decor_delay_ms - 14.0f) < 1e-5f, "default delay 14 ms");
    CHECK(fabsf(p.gain - 0.90f) < 1e-5f, "default gain 0.90");

    remove(path);
    vsurround_params_load(&p, path);
    CHECK(p.enable == 0, "missing config stays disabled");

    fp = fopen(path, "w");
    CHECK(fp != NULL, "write temp config");
    if (fp) {
        fputs("# comment\nenable = on\nwidth=1.8\nambience=0.5\n"
              "bass_mono_hz=250\ndecor_delay_ms=6.5\ngain=0.9\n"
              "width=99\n", fp);
        fclose(fp);
    }
    vsurround_params_load(&p, path);
    CHECK(p.enable == 1, "config enable=on");
    CHECK(p.width >= 1.99f && p.width <= 2.0f, "width clamped to 2.0");
    CHECK(fabsf(p.ambience - 0.5f) < 1e-5f, "ambience parsed");
    CHECK(fabsf(p.bass_mono_hz - 250.0f) < 1e-3f, "bass parsed");
    CHECK(fabsf(p.decor_delay_ms - 6.5f) < 1e-5f, "delay parsed");
    CHECK(fabsf(p.gain - 0.9f) < 1e-5f, "gain parsed");

    /* Invalid/non-finite values must be ignored, never propagated to DSP. */
    fp = fopen(path, "w");
    CHECK(fp != NULL, "write invalid config");
    if (fp) {
        fputs("enable=1\nwidth=nan\nambience=inf\nbass_mono_hz=abc\n"
              "decor_delay_ms=-inf\ngain=0.5junk\n", fp);
        fclose(fp);
    }
    vsurround_params_default(&p);
    vsurround_params_load(&p, path);
    CHECK(p.enable == 1, "invalid test keeps valid enable");
    CHECK(isfinite(p.width) && p.width >= 0.50f && p.width <= 2.0f, "width finite/default on NaN");
    CHECK(isfinite(p.ambience) && p.ambience >= 0.0f && p.ambience <= 1.0f, "ambience finite/default on inf");
    CHECK(isfinite(p.bass_mono_hz), "bass finite/default on text");
    CHECK(isfinite(p.decor_delay_ms), "delay finite/default on -inf");
    CHECK(isfinite(p.gain) && p.gain >= 0.5f && p.gain <= 1.0f, "gain finite/default on junk");

    /* [R279] exact legacy presets (beta119 /storage config after OTA) migrate
     * to the new audible presets; custom values stay untouched. */
    fp = fopen(path, "w");
    CHECK(fp != NULL, "write legacy standard config");
    if (fp) {
        fputs("enable=1\nwidth=1.45\nambience=0.30\nbass_mono_hz=180\n"
              "decor_delay_ms=0.35\ngain=0.95\n", fp);
        fclose(fp);
    }
    vsurround_params_load(&p, path);
    CHECK(p.enable == 1, "legacy config keeps enable");
    CHECK(fabsf(p.width - 2.00f) < 1e-5f && fabsf(p.ambience - 0.70f) < 1e-5f &&
          fabsf(p.decor_delay_ms - 14.0f) < 1e-5f && fabsf(p.gain - 0.90f) < 1e-5f,
          "legacy standard preset migrates to new standard");

    fp = fopen(path, "w");
    CHECK(fp != NULL, "write legacy light config");
    if (fp) {
        fputs("enable=1\nwidth=1.20\nambience=0.15\nbass_mono_hz=180\n"
              "decor_delay_ms=0.25\ngain=0.98\n", fp);
        fclose(fp);
    }
    vsurround_params_load(&p, path);
    CHECK(fabsf(p.width - 1.50f) < 1e-5f && fabsf(p.ambience - 0.35f) < 1e-5f &&
          fabsf(p.decor_delay_ms - 8.0f) < 1e-5f && fabsf(p.gain - 0.95f) < 1e-5f,
          "legacy light preset migrates to new light");

    fp = fopen(path, "w");
    CHECK(fp != NULL, "write legacy strong config");
    if (fp) {
        fputs("enable=1\nwidth=1.75\nambience=0.45\nbass_mono_hz=180\n"
              "decor_delay_ms=0.45\ngain=0.92\n", fp);
        fclose(fp);
    }
    vsurround_params_load(&p, path);
    CHECK(fabsf(p.width - 2.00f) < 1e-5f && fabsf(p.ambience - 1.00f) < 1e-5f &&
          fabsf(p.decor_delay_ms - 18.0f) < 1e-5f && fabsf(p.gain - 0.86f) < 1e-5f,
          "legacy strong preset migrates to new strong");

    fp = fopen(path, "w");
    CHECK(fp != NULL, "write custom config");
    if (fp) {
        fputs("enable=1\nwidth=1.50\nambience=0.40\nbass_mono_hz=180\n"
              "decor_delay_ms=8.0\ngain=0.92\n", fp);
        fclose(fp);
    }
    vsurround_params_load(&p, path);
    CHECK(fabsf(p.width - 1.50f) < 1e-5f && fabsf(p.ambience - 0.40f) < 1e-5f &&
          fabsf(p.decor_delay_ms - 8.0f) < 1e-5f && fabsf(p.gain - 0.92f) < 1e-5f,
          "custom config is not migrated");
    remove(path);
}

static void test_delay_clamp_and_buffer(void)
{
    vsurround_state_t st;
    vsurround_params_t p;
    const char *path = "/tmp/vsurround_delay_test.conf";
    FILE *fp = fopen(path, "w");

    CHECK(fp != NULL, "write delay config");
    if (fp) {
        fputs("enable=1\ndecor_delay_ms=99\n", fp);
        fclose(fp);
    }
    vsurround_params_load(&p, path);
    CHECK(fabsf(p.decor_delay_ms - 30.0f) < 1e-5f, "delay clamped to 30 ms");
    remove(path);

    make_params(&p, 1, 2.00f, 0.70f, 180.0f, 14.0f, 0.90f);
    CHECK(vsurround_init(&st, 48000, &p) == 0, "init delay 14ms");
    CHECK(st.delay_len == 672, "14ms delay is 672 samples at 48k");

    make_params(&p, 1, 2.00f, 0.70f, 180.0f, 30.0f, 0.90f);
    CHECK(vsurround_init(&st, 192000, &p) == 0, "init delay 30ms at 192k");
    CHECK(st.delay_len == 5760, "30ms delay fits buffer at 192k");
}

static void test_disabled_bypass(void)
{
    vsurround_state_t st;
    vsurround_params_t p;
    float l[64], r[64], l0[64], r0[64];
    int i;

    make_params(&p, 0, 2.00f, 0.70f, 180.0f, 14.0f, 0.90f);
    CHECK(vsurround_init(&st, 48000, &p) == 0, "init disabled");
    for (i = 0; i < 64; i++) {
        l[i] = sinf(0.1f * i);
        r[i] = cosf(0.07f * i);
        l0[i] = l[i];
        r0[i] = r[i];
    }
    vsurround_process(&st, l, r, 64);
    for (i = 0; i < 64; i++) {
        CHECK(l[i] == l0[i] && r[i] == r0[i], "disabled is bit-exact");
    }
}

static void test_center_anchor_and_mono(void)
{
    vsurround_state_t st;
    vsurround_params_t p;
    float l[2048], r[2048];
    int i;

    /* gain=1 keeps center level exactly; use low amplitude below limiter. */
    make_params(&p, 1, 2.00f, 0.70f, 180.0f, 14.0f, 1.0f);
    CHECK(vsurround_init(&st, 48000, &p) == 0, "init center");
    for (i = 0; i < 2048; i++) {
        float x = 0.2f * sinf(2.0f * 3.14159265f * 440.0f * i / 48000.0f);
        l[i] = x;
        r[i] = x;
    }
    vsurround_process(&st, l, r, 2048);
    for (i = 0; i < 2048; i++) {
        CHECK(fabsf(l[i] - r[i]) < 1e-6f, "center stays centered");
        CHECK(fabsf(l[i] - 0.2f * sinf(2.0f * 3.14159265f * 440.0f * i / 48000.0f)) < 1e-4f,
              "center level unchanged at gain=1");
    }
}

static float side_energy(const float *l, const float *r, int n)
{
    float e = 0.0f;
    int i;

    for (i = n / 2; i < n; i++) {
        float s = 0.5f * (l[i] - r[i]);
        e += s * s;
    }
    return e;
}

static void test_side_widening_and_bass_mono(void)
{
    vsurround_state_t st;
    vsurround_params_t p;
    float l[4800], r[4800], l_in[4800], r_in[4800];
    float e_in, e_out;
    int i;

    make_params(&p, 1, 2.00f, 0.70f, 180.0f, 14.0f, 1.0f);

    /* Anti-phase high-frequency side signal should be widened. */
    CHECK(vsurround_init(&st, 48000, &p) == 0, "init widen");
    for (i = 0; i < 4800; i++) {
        float x = 0.2f * sinf(2.0f * 3.14159265f * 2000.0f * i / 48000.0f);
        l[i] = x;
        r[i] = -x;
        l_in[i] = l[i];
        r_in[i] = r[i];
    }
    vsurround_process(&st, l, r, 4800);
    e_in = side_energy(l_in, r_in, 4800);
    e_out = side_energy(l, r, 4800);
    CHECK(e_out > e_in * 1.8f, "high-frequency side strongly widened");

    /* Anti-phase 60Hz bass should be mostly removed from the side path. */
    CHECK(vsurround_init(&st, 48000, &p) == 0, "init bass");
    for (i = 0; i < 4800; i++) {
        float x = 0.2f * sinf(2.0f * 3.14159265f * 60.0f * i / 48000.0f);
        l[i] = x;
        r[i] = -x;
        l_in[i] = l[i];
        r_in[i] = r[i];
    }
    vsurround_process(&st, l, r, 4800);
    e_in = side_energy(l_in, r_in, 4800);
    e_out = side_energy(l, r, 4800);
    CHECK(e_out < e_in * 0.1f, "60Hz anti-phase bass kept centered");
}

static void test_normal_stereo_effect(void)
{
    vsurround_state_t st;
    vsurround_params_t p;
    float l[4800], r[4800], l_in[4800], r_in[4800];
    float e_in = 0.0f, e_out = 0.0f, p_in = 0.0f, p_out = 0.0f;
    int i;

    make_params(&p, 1, 2.00f, 0.70f, 180.0f, 14.0f, 0.90f);
    CHECK(vsurround_init(&st, 48000, &p) == 0, "init normal stereo");
    for (i = 0; i < 4800; i++) {
        float lv = 0.2f * sinf(2.0f * 3.14159265f * 440.0f * i / 48000.0f);
        float rv = 0.2f * sinf(2.0f * 3.14159265f * 440.0f * i / 48000.0f + 0.6f);
        l[i] = l_in[i] = lv;
        r[i] = r_in[i] = rv;
    }
    vsurround_process(&st, l, r, 4800);
    for (i = 2400; i < 4800; i++) {
        float s_in = 0.5f * (l_in[i] - r_in[i]);
        float s_out = 0.5f * (l[i] - r[i]);
        e_in += s_in * s_in;
        e_out += s_out * s_out;
        p_in += l_in[i] * l_in[i] + r_in[i] * r_in[i];
        p_out += l[i] * l[i] + r[i] * r[i];
    }
    CHECK(e_out > e_in * 1.8f, "normal stereo side energy clearly increases");
    CHECK(p_out > p_in * 0.60f && p_out < p_in * 2.0f, "normal stereo loudness stays sane");
    CHECK(l[3000] != l_in[3000] || r[3000] != r_in[3000], "normal stereo is actually processed");
}

static void test_limiter_and_stability(void)
{
    vsurround_state_t st;
    vsurround_params_t p;
    float l[1024], r[1024];
    int i;

    make_params(&p, 1, 2.0f, 1.0f, 180.0f, 30.0f, 1.0f);
    CHECK(vsurround_init(&st, 48000, &p) == 0, "init limiter");
    for (i = 0; i < 1024; i++) {
        l[i] = 1.0f;
        r[i] = -1.0f;
    }
    vsurround_process(&st, l, r, 1024);
    for (i = 0; i < 1024; i++) {
        CHECK(isfinite(l[i]) && isfinite(r[i]), "finite output");
        CHECK(fabsf(l[i]) <= 1.0f && fabsf(r[i]) <= 1.0f, "output bounded");
    }
}

int main(void)
{
    test_config();
    test_delay_clamp_and_buffer();
    test_disabled_bypass();
    test_center_anchor_and_mono();
    test_side_widening_and_bass_mono();
    test_normal_stereo_effect();
    test_limiter_and_stability();
    if (failures) {
        fprintf(stderr, "vsurround tests: %d FAILED\n", failures);
        return 1;
    }
    printf("vsurround tests: all PASS\n");
    return 0;
}