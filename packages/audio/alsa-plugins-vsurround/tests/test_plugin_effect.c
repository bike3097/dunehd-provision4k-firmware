/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * [R269] Host integration test: write deterministic stereo S16_LE frames
 * through the vsurround plugin (slave = ALSA file plugin) and optionally dump
 * the exact input bytes for bit-exact bypass comparison.
 */
#include <alsa/asoundlib.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv)
{
    const char *dev = argc > 1 ? argv[1] : "vstest";
    short buf[480 * 2];
    snd_pcm_t *pcm;
    snd_pcm_hw_params_t *params;
    snd_pcm_sw_params_t *sw;
    snd_pcm_uframes_t frames = 480;
    snd_pcm_uframes_t buffer = 1920;
    unsigned int rate = 48000;
    FILE *fp;
    int err;
    int i;

    for (i = 0; i < 480; i++) {
        double t = 2.0 * 3.14159265358979323846 * 440.0 * i / 48000.0;
        double l = 0.2 * sin(t);
        double r = 0.2 * sin(t + 0.6);
        buf[2 * i] = (short)(l * 32767.0);
        buf[2 * i + 1] = (short)(r * 32767.0);
    }
    if (argc > 2) {
        fp = fopen(argv[2], "wb");
        if (!fp) {
            perror("fopen");
            return 1;
        }
        if (fwrite(buf, sizeof(short), 480 * 2, fp) != 480 * 2) {
            fclose(fp);
            return 1;
        }
        fclose(fp);
    }
    err = snd_pcm_open(&pcm, dev, SND_PCM_STREAM_PLAYBACK, 0);
    if (err < 0) {
        fprintf(stderr, "open %s: %s\n", dev, snd_strerror(err));
        return 2;
    }
    snd_pcm_hw_params_alloca(&params);
    snd_pcm_hw_params_any(pcm, params);
    err = snd_pcm_hw_params_set_access(pcm, params, SND_PCM_ACCESS_RW_INTERLEAVED);
    if (err < 0)
        goto fail;
    err = snd_pcm_hw_params_set_format(pcm, params, SND_PCM_FORMAT_S16_LE);
    if (err < 0)
        goto fail;
    err = snd_pcm_hw_params_set_channels(pcm, params, 2);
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
    err = (int)snd_pcm_writei(pcm, buf, frames);
    if (err < 0)
        goto fail;
    snd_pcm_drain(pcm);
    snd_pcm_close(pcm);
    return 0;

fail:
    fprintf(stderr, "effect test fail: %s\n", snd_strerror(err));
    snd_pcm_close(pcm);
    return 3;
}
