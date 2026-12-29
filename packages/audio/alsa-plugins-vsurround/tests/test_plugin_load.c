/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * [R269] Host smoke test: load libasound_module_pcm_vsurround through ALSA
 * with a "null" slave and write S16/S32/FLOAT, 1ch/2ch/6ch frames.
 */
#include <alsa/asoundlib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int test_one(const char *dev, snd_pcm_format_t fmt, unsigned int ch)
{
    snd_pcm_t *pcm;
    snd_pcm_hw_params_t *params;
    snd_pcm_sw_params_t *sw;
    snd_pcm_uframes_t frames = 480;
    snd_pcm_uframes_t buffer = 1920;
    unsigned int rate = 48000;
    size_t bps = (size_t)snd_pcm_format_width(fmt) / 8;
    unsigned char *buf;
    int err;

    buf = calloc((size_t)frames * ch, bps);
    if (!buf)
        return -1;
    err = snd_pcm_open(&pcm, dev, SND_PCM_STREAM_PLAYBACK, 0);
    if (err < 0) {
        fprintf(stderr, "open %s: %s\n", dev, snd_strerror(err));
        free(buf);
        return 1;
    }
    snd_pcm_hw_params_alloca(&params);
    snd_pcm_hw_params_any(pcm, params);
    err = snd_pcm_hw_params_set_access(pcm, params, SND_PCM_ACCESS_RW_INTERLEAVED);
    if (err < 0)
        goto fail;
    err = snd_pcm_hw_params_set_format(pcm, params, fmt);
    if (err < 0)
        goto fail;
    err = snd_pcm_hw_params_set_channels(pcm, params, ch);
    if (err < 0)
        goto fail;
    err = snd_pcm_hw_params_set_rate_near(pcm, params, &rate, 0);
    if (err < 0)
        goto fail;
    snd_pcm_hw_params_set_period_size_near(pcm, params, &frames, 0);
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
    /* Non-zero pattern for S16/FLOAT; S32 zero is also a valid pass-through. */
    if (fmt == SND_PCM_FORMAT_S16_LE) {
        short *s = (short *)buf;
        unsigned int i;
        for (i = 0; i < frames * ch; i++)
            s[i] = (short)(i * 17 - 1000);
    } else if (fmt == SND_PCM_FORMAT_FLOAT_LE) {
        float *f = (float *)buf;
        unsigned int i;
        for (i = 0; i < frames * ch; i++)
            f[i] = (float)((int)(i % 200) - 100) / 200.0f;
    }
    err = (int)snd_pcm_writei(pcm, buf, frames);
    if (err < 0)
        goto fail;
    snd_pcm_drain(pcm);
    snd_pcm_close(pcm);
    free(buf);
    printf("plugin open/write OK dev=%s fmt=%s ch=%u rate=%u frames=%u\n",
           dev, snd_pcm_format_name(fmt), ch, rate, (unsigned int)frames);
    return 0;

fail:
    fprintf(stderr, "fail dev=%s fmt=%s ch=%u: %s\n",
            dev, snd_pcm_format_name(fmt), ch, snd_strerror(err));
    snd_pcm_close(pcm);
    free(buf);
    return 2;
}

int main(int argc, char **argv)
{
    const char *dev = argc > 1 ? argv[1] : "vstest";
    static const snd_pcm_format_t fmts[] = {
        SND_PCM_FORMAT_S16_LE,
        SND_PCM_FORMAT_S32_LE,
        SND_PCM_FORMAT_FLOAT_LE,
    };
    size_t i;

    for (i = 0; i < sizeof(fmts) / sizeof(fmts[0]); i++) {
        if (test_one(dev, fmts[i], 2) != 0)
            return 1;
    }
    if (test_one(dev, SND_PCM_FORMAT_S16_LE, 1) != 0)
        return 1;
    if (test_one(dev, SND_PCM_FORMAT_S16_LE, 6) != 0)
        return 1;
    return 0;
}
