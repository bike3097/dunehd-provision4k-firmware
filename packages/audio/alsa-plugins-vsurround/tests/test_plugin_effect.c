/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * [R269/R271] Host integration test: write deterministic stereo frames
 * through the vsurround plugin (slave = ALSA file plugin) in S16_LE,
 * S32_LE or FLOAT_LE, and optionally dump the exact input bytes for
 * bit-exact bypass comparison.
 *
 * Usage: test_plugin_effect <device> <s16|s32|float> [input.raw]
 */
#include <alsa/asoundlib.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define FRAMES 480
#define CHANNELS 2

static void gen_float(float *buf, int frames)
{
    int i;

    for (i = 0; i < frames; i++) {
        double t = 2.0 * 3.14159265358979323846 * 440.0 * i / 48000.0;
        buf[2 * i] = (float)(0.2 * sin(t));
        buf[2 * i + 1] = (float)(0.2 * sin(t + 0.6));
    }
}

int main(int argc, char **argv)
{
    const char *dev = argc > 1 ? argv[1] : "vstest";
    const char *fmt_name = argc > 2 ? argv[2] : "s16";
    snd_pcm_format_t fmt;
    void *buf = NULL;
    size_t frame_bytes;
    int frames = FRAMES;
    snd_pcm_t *pcm;
    snd_pcm_hw_params_t *params;
    snd_pcm_sw_params_t *sw;
    snd_pcm_uframes_t period = FRAMES;
    snd_pcm_uframes_t buffer = 1920;
    unsigned int rate = 48000;
    FILE *fp;
    int err;
    int i;

    if (!strcmp(fmt_name, "s16")) {
        short *p;
        float f[FRAMES * CHANNELS];

        fmt = SND_PCM_FORMAT_S16_LE;
        frame_bytes = CHANNELS * sizeof(short);
        buf = calloc((size_t)frames, frame_bytes);
        if (!buf)
            return 1;
        p = (short *)buf;
        gen_float(f, frames);
        for (i = 0; i < FRAMES * CHANNELS; i++)
            p[i] = (short)lrintf(f[i] * 32767.0f);
    } else if (!strcmp(fmt_name, "s32")) {
        int32_t *p;
        float f[FRAMES * CHANNELS];

        fmt = SND_PCM_FORMAT_S32_LE;
        frame_bytes = CHANNELS * sizeof(int32_t);
        buf = calloc((size_t)frames, frame_bytes);
        if (!buf)
            return 1;
        p = (int32_t *)buf;
        gen_float(f, frames);
        for (i = 0; i < FRAMES * CHANNELS; i++)
            p[i] = (int32_t)llrint((double)f[i] * 2147483647.0);
    } else if (!strcmp(fmt_name, "float")) {
        fmt = SND_PCM_FORMAT_FLOAT_LE;
        frame_bytes = CHANNELS * sizeof(float);
        buf = calloc((size_t)frames, frame_bytes);
        if (!buf)
            return 1;
        gen_float((float *)buf, frames);
    } else {
        fprintf(stderr, "unknown format %s\n", fmt_name);
        return 1;
    }

    if (argc > 3) {
        fp = fopen(argv[3], "wb");
        if (!fp) {
            perror("fopen");
            free(buf);
            return 1;
        }
        if (fwrite(buf, frame_bytes, (size_t)frames, fp) != (size_t)frames) {
            fclose(fp);
            free(buf);
            return 1;
        }
        fclose(fp);
    }
    err = snd_pcm_open(&pcm, dev, SND_PCM_STREAM_PLAYBACK, 0);
    if (err < 0) {
        fprintf(stderr, "open %s: %s\n", dev, snd_strerror(err));
        free(buf);
        return 2;
    }
    snd_pcm_hw_params_alloca(&params);
    snd_pcm_hw_params_any(pcm, params);
    err = snd_pcm_hw_params_set_access(pcm, params, SND_PCM_ACCESS_RW_INTERLEAVED);
    if (err < 0)
        goto fail;
    err = snd_pcm_hw_params_set_format(pcm, params, fmt);
    if (err < 0)
        goto fail;
    err = snd_pcm_hw_params_set_channels(pcm, params, CHANNELS);
    if (err < 0)
        goto fail;
    err = snd_pcm_hw_params_set_rate_near(pcm, params, &rate, 0);
    if (err < 0)
        goto fail;
    snd_pcm_hw_params_set_period_size_near(pcm, params, &period, 0);
    snd_pcm_hw_params_set_buffer_size_near(pcm, params, &buffer);
    err = snd_pcm_hw_params(pcm, params);
    if (err < 0)
        goto fail;
    snd_pcm_sw_params_alloca(&sw);
    snd_pcm_sw_params_current(pcm, sw);
    snd_pcm_sw_params_set_start_threshold(pcm, sw, 1);
    err = snd_pcm_sw_params(pcm, sw);
    if (err < 0)
        goto fail;
    err = snd_pcm_prepare(pcm);
    if (err < 0)
        goto fail;
    err = (int)snd_pcm_writei(pcm, buf, (snd_pcm_uframes_t)frames);
    if (err < 0)
        goto fail;
    snd_pcm_drain(pcm);
    snd_pcm_close(pcm);
    free(buf);
    return 0;

fail:
    fprintf(stderr, "effect test fail (%s): %s\n", fmt_name, snd_strerror(err));
    snd_pcm_close(pcm);
    free(buf);
    return 3;
}
