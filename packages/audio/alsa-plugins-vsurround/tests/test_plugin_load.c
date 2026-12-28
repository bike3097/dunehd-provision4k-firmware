/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * [R269] Host smoke test: load libasound_module_pcm_vsurround through ALSA
 * with a "null" slave and write stereo S16_LE frames (enable=0 and enable=1).
 */
#include <alsa/asoundlib.h>
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv)
{
    const char *dev = argc > 1 ? argv[1] : "vstest";
    snd_pcm_t *pcm;
    snd_pcm_hw_params_t *params;
    snd_pcm_sw_params_t *sw;
    snd_pcm_uframes_t frames = 480;
    snd_pcm_uframes_t buffer = 1920;
    unsigned int rate = 48000;
    short buf[480 * 2];
    int err;
    int i;

    err = snd_pcm_open(&pcm, dev, SND_PCM_STREAM_PLAYBACK, 0);
    if (err < 0) {
        fprintf(stderr, "open %s: %s\n", dev, snd_strerror(err));
        return 1;
    }
    snd_pcm_hw_params_alloca(&params);
    snd_pcm_hw_params_any(pcm, params);
    err = snd_pcm_hw_params_set_access(pcm, params, SND_PCM_ACCESS_RW_INTERLEAVED);
    if (err < 0)
        goto fail_hw;
    err = snd_pcm_hw_params_set_format(pcm, params, SND_PCM_FORMAT_S16_LE);
    if (err < 0)
        goto fail_hw;
    err = snd_pcm_hw_params_set_channels(pcm, params, 2);
    if (err < 0)
        goto fail_hw;
    err = snd_pcm_hw_params_set_rate_near(pcm, params, &rate, 0);
    if (err < 0)
        goto fail_hw;
    snd_pcm_hw_params_set_period_size_near(pcm, params, &frames, 0);
    snd_pcm_hw_params_set_buffer_size_near(pcm, params, &buffer);
    err = snd_pcm_hw_params(pcm, params);
    if (err < 0)
        goto fail_hw;
    snd_pcm_sw_params_alloca(&sw);
    snd_pcm_sw_params_current(pcm, sw);
    snd_pcm_sw_params_set_start_threshold(pcm, sw, 1);
    err = snd_pcm_sw_params(pcm, sw);
    if (err < 0)
        goto fail_sw;
    err = snd_pcm_prepare(pcm);
    if (err < 0)
        goto fail_prep;
    for (i = 0; i < 480; i++) {
        buf[2 * i] = (short)(1000 + i);
        buf[2 * i + 1] = (short)(-1000 - i);
    }
    err = (int)snd_pcm_writei(pcm, buf, frames);
    if (err < 0)
        goto fail_wr;
    snd_pcm_drain(pcm);
    snd_pcm_close(pcm);
    printf("plugin open/write OK dev=%s rate=%u frames=%u\n",
           dev, rate, (unsigned int)frames);
    return 0;

fail_hw:
    fprintf(stderr, "hw_params: %s\n", snd_strerror(err));
    snd_pcm_close(pcm);
    return 2;
fail_sw:
    fprintf(stderr, "sw_params: %s\n", snd_strerror(err));
    snd_pcm_close(pcm);
    return 3;
fail_prep:
    fprintf(stderr, "prepare: %s\n", snd_strerror(err));
    snd_pcm_close(pcm);
    return 4;
fail_wr:
    fprintf(stderr, "write: %s\n", snd_strerror(err));
    snd_pcm_close(pcm);
    return 5;
}