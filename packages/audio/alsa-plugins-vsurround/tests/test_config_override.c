/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * [R269] Host check: optional ALSA override maps pcm.hdmi/pcm.surround71 to
 * vsurround and leaves pcm.iec958 out of the plugin.
 */
#include <alsa/asoundlib.h>
#include <stdio.h>
#include <string.h>

static int type_is(snd_config_t *top, const char *path, const char *want)
{
    snd_config_t *node = NULL;
    const char *val = NULL;

    if (snd_config_search(top, path, &node) < 0)
        return 0;
    if (snd_config_get_string(node, &val) < 0)
        return 0;
    return val && strcmp(val, want) == 0;
}

int main(void)
{
    snd_config_t *top = NULL;

    if (snd_config_update_ref(&top) < 0) {
        fprintf(stderr, "snd_config_update_ref failed\n");
        return 1;
    }
    if (!type_is(top, "pcm.hdmi.type", "vsurround")) {
        fprintf(stderr, "pcm.hdmi.type is not vsurround\n");
        snd_config_unref(top);
        return 2;
    }
    if (!type_is(top, "pcm.surround71.type", "vsurround")) {
        fprintf(stderr, "pcm.surround71.type is not vsurround\n");
        snd_config_unref(top);
        return 3;
    }
    if (type_is(top, "pcm.iec958.type", "vsurround")) {
        fprintf(stderr, "pcm.iec958 must not be wrapped by vsurround\n");
        snd_config_unref(top);
        return 4;
    }
    snd_config_unref(top);
    printf("override config: pcm.hdmi/surround71=vsurround, iec958 untouched\n");
    return 0;
}
