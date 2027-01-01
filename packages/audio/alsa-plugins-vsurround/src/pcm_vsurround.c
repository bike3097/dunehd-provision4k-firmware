/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * [R269] ALSA PCM plugin: lightweight virtual surround for TV stereo speakers.
 *
 * Plugin name: vsurround
 * Install path: /usr/lib/alsa/libasound_module_pcm_vsurround.so
 *
 * Accepts 1..8 channel PCM (S16_LE / S32_LE / FLOAT_LE). Only 2-channel PCM is
 * processed; mono and multichannel PCM are passed through bit-exact so the plugin
 * never narrows what the stock PCM chain can open. When the config
 * file (/storage/.config/vsurround.conf, default enable=0) is disabled or
 * absent, all channels are passed through bit-exact.
 */
#include <alsa/asoundlib.h>
#include <alsa/pcm_external.h>
#include <errno.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "vsurround_core.h"

typedef struct {
    snd_pcm_extplug_t ext;
    vsurround_state_t dsp;
    char config_path[256];
    int has_config_path;
} vsurround_t;

/* Copy a bounded config path and reject truncation instead of silently
 * opening a different file; avoids non-checked C string APIs and keeps the
 * error path explicit. */
static int copy_config_path(char *dst, size_t size, const char *src)
{
    size_t len = strlen(src);
    size_t i;

    if (len >= size)
        return -1;
    for (i = 0; i <= len; i++)
        dst[i] = src[i];
    return 0;
}

static inline void *area_addr(const snd_pcm_channel_area_t *area,
                              snd_pcm_uframes_t offset)
{
    unsigned int bitofs = area->first + area->step * (unsigned int)offset;
    return (char *)area->addr + bitofs / 8;
}

static inline size_t area_step_bytes(const snd_pcm_channel_area_t *area)
{
    return area->step / 8;
}

static float clamp_sample(float x)
{
    if (x > 1.0f)
        return 1.0f;
    if (x < -1.0f)
        return -1.0f;
    return x;
}

static int16_t float_to_s16(float x)
{
    float y = clamp_sample(x) * 32767.0f;
    if (y > 32767.0f)
        y = 32767.0f;
    if (y < -32768.0f)
        y = -32768.0f;
    return (int16_t)lrintf(y);
}

static int32_t float_to_s32(float x)
{
    double y = (double)clamp_sample(x) * 2147483647.0;
    if (y > 2147483647.0)
        y = 2147483647.0;
    if (y < -2147483648.0)
        y = -2147483648.0;
    return (int32_t)llrint(y);
}

static snd_pcm_sframes_t transfer_2ch(snd_pcm_extplug_t *ext,
                                      const snd_pcm_channel_area_t *dst_areas,
                                      snd_pcm_uframes_t dst_offset,
                                      const snd_pcm_channel_area_t *src_areas,
                                      snd_pcm_uframes_t src_offset,
                                      snd_pcm_uframes_t size)
{
    vsurround_t *v = (vsurround_t *)ext->private_data;
    char *src[2];
    char *dst[2];
    size_t sstep[2];
    size_t dstep[2];
    float lbuf[128];
    float rbuf[128];
    snd_pcm_uframes_t done = 0;

    src[0] = (char *)area_addr(&src_areas[0], src_offset);
    src[1] = (char *)area_addr(&src_areas[1], src_offset);
    dst[0] = (char *)area_addr(&dst_areas[0], dst_offset);
    dst[1] = (char *)area_addr(&dst_areas[1], dst_offset);
    sstep[0] = area_step_bytes(&src_areas[0]);
    sstep[1] = area_step_bytes(&src_areas[1]);
    dstep[0] = area_step_bytes(&dst_areas[0]);
    dstep[1] = area_step_bytes(&dst_areas[1]);

    while (done < size) {
        snd_pcm_uframes_t n = size - done;
        snd_pcm_uframes_t i;

        if (n > 128)
            n = 128;
        for (i = 0; i < n; i++) {
            switch (ext->format) {
            case SND_PCM_FORMAT_S16_LE:
                lbuf[i] = (float)(*(const int16_t *)(src[0] + i * sstep[0])) / 32768.0f;
                rbuf[i] = (float)(*(const int16_t *)(src[1] + i * sstep[1])) / 32768.0f;
                break;
            case SND_PCM_FORMAT_S32_LE:
                lbuf[i] = (float)((double)(*(const int32_t *)(src[0] + i * sstep[0])) /
                                  2147483648.0);
                rbuf[i] = (float)((double)(*(const int32_t *)(src[1] + i * sstep[1])) /
                                  2147483648.0);
                break;
            case SND_PCM_FORMAT_FLOAT_LE:
                lbuf[i] = *(const float *)(src[0] + i * sstep[0]);
                rbuf[i] = *(const float *)(src[1] + i * sstep[1]);
                break;
            default:
                return 0;
            }
        }
        vsurround_process(&v->dsp, lbuf, rbuf, (size_t)n);
        for (i = 0; i < n; i++) {
            switch (ext->format) {
            case SND_PCM_FORMAT_S16_LE:
                *(int16_t *)(dst[0] + i * dstep[0]) = float_to_s16(lbuf[i]);
                *(int16_t *)(dst[1] + i * dstep[1]) = float_to_s16(rbuf[i]);
                break;
            case SND_PCM_FORMAT_S32_LE:
                *(int32_t *)(dst[0] + i * dstep[0]) = float_to_s32(lbuf[i]);
                *(int32_t *)(dst[1] + i * dstep[1]) = float_to_s32(rbuf[i]);
                break;
            case SND_PCM_FORMAT_FLOAT_LE:
                *(float *)(dst[0] + i * dstep[0]) = clamp_sample(lbuf[i]);
                *(float *)(dst[1] + i * dstep[1]) = clamp_sample(rbuf[i]);
                break;
            default:
                return 0;
            }
        }
        src[0] += n * sstep[0];
        src[1] += n * sstep[1];
        dst[0] += n * dstep[0];
        dst[1] += n * dstep[1];
        done += n;
    }
    return (snd_pcm_sframes_t)size;
}

static int format_supported(snd_pcm_format_t fmt)
{
    return fmt == SND_PCM_FORMAT_S16_LE || fmt == SND_PCM_FORMAT_S32_LE ||
           fmt == SND_PCM_FORMAT_FLOAT_LE;
}

static snd_pcm_sframes_t vsurround_transfer(snd_pcm_extplug_t *ext,
                                            const snd_pcm_channel_area_t *dst_areas,
                                            snd_pcm_uframes_t dst_offset,
                                            const snd_pcm_channel_area_t *src_areas,
                                            snd_pcm_uframes_t src_offset,
                                            snd_pcm_uframes_t size)
{
    const vsurround_t *v = (const vsurround_t *)ext->private_data;

    /* Fail-safe pass-through: any unexpected format/channel combination or
     * disabled config must never fail playback. */
    if (ext->channels != 2 || ext->slave_channels != 2 ||
        ext->format != ext->slave_format || !v->dsp.params.enable ||
        !format_supported(ext->format)) {
        if (ext->channels == ext->slave_channels &&
            ext->format == ext->slave_format) {
            snd_pcm_areas_copy(dst_areas, dst_offset, src_areas, src_offset,
                               ext->channels, size, ext->format);
            return (snd_pcm_sframes_t)size;
        }
        return 0;
    }
    return transfer_2ch(ext, dst_areas, dst_offset, src_areas, src_offset, size);
}

static int vsurround_init_cb(snd_pcm_extplug_t *ext)
{
    vsurround_t *v = (vsurround_t *)ext->private_data;
    vsurround_params_t params;

    vsurround_params_load(&params, v->has_config_path ? v->config_path
                                                      : vsurround_config_path());
    if (vsurround_init(&v->dsp, ext->rate, &params) < 0) {
        vsurround_params_default(&params);
        params.enable = 0;
        if (vsurround_init(&v->dsp, ext->rate ? ext->rate : 48000, &params) < 0)
            return -EINVAL;
    }
    return 0;
}

static int vsurround_close_cb(snd_pcm_extplug_t *ext)
{
    (void)ext;
    return 0;
}

static void vsurround_dump_cb(snd_pcm_extplug_t *ext, snd_output_t *out)
{
    const vsurround_t *v = (const vsurround_t *)ext->private_data;

    snd_output_printf(out, "Virtual Surround (TV stereo) plugin\n");
    snd_output_printf(out, "  enable=%d width=%.2f ambience=%.2f bass_mono_hz=%.0f "
                      "decor_delay_ms=%.2f gain=%.2f\n",
                      v->dsp.params.enable, v->dsp.params.width,
                      v->dsp.params.ambience, v->dsp.params.bass_mono_hz,
                      v->dsp.params.decor_delay_ms, v->dsp.params.gain);
    snd_output_printf(out, "  config=%s\n",
                      v->has_config_path ? v->config_path : vsurround_config_path());
}

static unsigned int vsurround_chmap[8][8] = {
    { SND_CHMAP_MONO },
    { SND_CHMAP_FL, SND_CHMAP_FR },
    { SND_CHMAP_FL, SND_CHMAP_FR, SND_CHMAP_FC },
    { SND_CHMAP_FL, SND_CHMAP_FR, SND_CHMAP_RL, SND_CHMAP_RR },
    { SND_CHMAP_FL, SND_CHMAP_FR, SND_CHMAP_RL, SND_CHMAP_RR, SND_CHMAP_FC },
    { SND_CHMAP_FL, SND_CHMAP_FR, SND_CHMAP_RL, SND_CHMAP_RR, SND_CHMAP_FC,
      SND_CHMAP_LFE },
    { SND_CHMAP_FL, SND_CHMAP_FR, SND_CHMAP_RL, SND_CHMAP_RR, SND_CHMAP_FC,
      SND_CHMAP_LFE, SND_CHMAP_UNKNOWN },
    { SND_CHMAP_FL, SND_CHMAP_FR, SND_CHMAP_RL, SND_CHMAP_RR, SND_CHMAP_FC,
      SND_CHMAP_LFE, SND_CHMAP_SL, SND_CHMAP_SR },
};

static snd_pcm_chmap_query_t **vsurround_query_chmaps(snd_pcm_extplug_t *ext)
{
    snd_pcm_chmap_query_t **maps;
    int i;

    (void)ext;
    maps = calloc(9, sizeof(*maps));
    if (!maps)
        return NULL;
    for (i = 0; i < 8; i++) {
        snd_pcm_chmap_query_t *p;
        unsigned int channels = (unsigned int)(i + 1);
        unsigned int c;

        p = maps[i] = calloc(1, sizeof(*p) +
                  channels * sizeof(p->map.pos[0]));
        if (!p) {
            int j;

            for (j = 0; j < i; j++)
                free(maps[j]);
            free(maps);
            return NULL;
        }
        p->type = SND_CHMAP_TYPE_FIXED;
        p->map.channels = channels;
        for (c = 0; c < channels; c++)
            p->map.pos[c] = vsurround_chmap[i][c];
    }
    return maps;
}

/* ALSA extplug callback ABI fixes the non-const parameter type; ext is only read. */
// cppcheck-suppress constParameterCallback
static snd_pcm_chmap_t *vsurround_get_chmap(snd_pcm_extplug_t *ext)
{
    snd_pcm_chmap_t *map;
    unsigned int c;

    if (ext->channels < 1 || ext->channels > 8)
        return NULL;
    map = malloc(sizeof(*map) + ext->channels * sizeof(map->pos[0]));
    if (!map)
        return NULL;
    map->channels = ext->channels;
    for (c = 0; c < ext->channels; c++)
        map->pos[c] = vsurround_chmap[ext->channels - 1][c];
    return map;
}

static const snd_pcm_extplug_callback_t vsurround_callback = {
    .transfer = vsurround_transfer,
    .init = vsurround_init_cb,
    .close = vsurround_close_cb,
    .dump = vsurround_dump_cb,
    .query_chmaps = vsurround_query_chmaps,
    .get_chmap = vsurround_get_chmap,
};

SND_PCM_PLUGIN_DEFINE_FUNC(vsurround)
{
    snd_config_iterator_t i;
    snd_config_iterator_t next;
    snd_config_t *slave = NULL;
    vsurround_t *v;
    int err;

    v = calloc(1, sizeof(*v));
    if (!v)
        return -ENOMEM;
    snd_config_for_each(i, next, conf) {
        snd_config_t *n = snd_config_iterator_entry(i);
        const char *id;

        if (snd_config_get_id(n, &id) < 0)
            continue;
        if (strcmp(id, "comment") == 0 || strcmp(id, "type") == 0 ||
            strcmp(id, "hint") == 0)
            continue;
        if (strcmp(id, "slave") == 0) {
            slave = n;
            continue;
        }
        if (strcmp(id, "config") == 0) {
            const char *path = NULL;
            if (snd_config_get_string(n, &path) < 0 || !path) {
                SNDERR("vsurround: invalid config path");
                free(v);
                return -EINVAL;
            }
            if (copy_config_path(v->config_path, sizeof(v->config_path), path) < 0) {
                SNDERR("vsurround: config path too long");
                free(v);
                return -EINVAL;
            }
            v->has_config_path = 1;
            continue;
        }
        SNDERR("vsurround: unknown field %s", id);
        free(v);
        return -EINVAL;
    }
    if (!slave) {
        SNDERR("vsurround: no slave configuration");
        free(v);
        return -EINVAL;
    }
    v->ext.version = SND_PCM_EXTPLUG_VERSION;
    v->ext.name = "Virtual Surround (TV stereo)";
    v->ext.callback = &vsurround_callback;
    v->ext.private_data = v;
    vsurround_params_default(&v->dsp.params);

    err = snd_pcm_extplug_create(&v->ext, name, root, slave, stream, mode);
    if (err < 0) {
        free(v);
        return err;
    }

    {
        static const unsigned int fmtlist[] = {
            SND_PCM_FORMAT_S16_LE,
            SND_PCM_FORMAT_S32_LE,
            SND_PCM_FORMAT_FLOAT_LE,
        };

        snd_pcm_extplug_set_param_list(&v->ext, SND_PCM_EXTPLUG_HW_FORMAT,
                                       sizeof(fmtlist) / sizeof(fmtlist[0]), fmtlist);
        snd_pcm_extplug_set_slave_param_list(&v->ext, SND_PCM_EXTPLUG_HW_FORMAT,
                                             sizeof(fmtlist) / sizeof(fmtlist[0]), fmtlist);
        /* Allow mono (bit-exact pass-through) so the wrapper never narrows the
         * stock device's channel range; only 2ch is processed by the DSP. */
        snd_pcm_extplug_set_param_minmax(&v->ext, SND_PCM_EXTPLUG_HW_CHANNELS, 1, 8);
        snd_pcm_extplug_set_slave_param_minmax(&v->ext, SND_PCM_EXTPLUG_HW_CHANNELS, 1, 8);
        /* This filter does not convert sample formats or channel counts:
         * keep client and slave linked so negotiation can never pick a
         * mismatched pair (which would stall snd_pcm_writei). */
        snd_pcm_extplug_set_param_link(&v->ext, SND_PCM_EXTPLUG_HW_FORMAT, 1);
        snd_pcm_extplug_set_param_link(&v->ext, SND_PCM_EXTPLUG_HW_CHANNELS, 1);
    }

    *pcmp = v->ext.pcm;
    return 0;
}

SND_PCM_PLUGIN_SYMBOL(vsurround)