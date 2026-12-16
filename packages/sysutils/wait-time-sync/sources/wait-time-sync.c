/* SPDX-License-Identifier: GPL-2.0 */
/* Copyright (C) 2020-present Team LibreELEC (https://libreelec.tv) */

/* R15 static-analysis fix: usleep() is an XSI/POSIX extension that is hidden
 * under strict ISO C11 (-std=c11). Define the feature macro before any header
 * so clang-tidy -std=c11 and strict builds declare it correctly. */
#ifndef _DEFAULT_SOURCE
/* NOLINT(bugprone-reserved-identifier,cert-dcl37-c,cert-dcl51-cpp):
 * glibc/XSI feature-test macros are required by POSIX to use the reserved
 * _DEFAULT_SOURCE spelling; renaming it would disable the usleep() prototype. */
#define _DEFAULT_SOURCE 1  // NOLINT(cert-dcl37-c,cert-dcl51-cpp,bugprone-reserved-identifier)
#endif

#include <sys/timex.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <string.h>
#include <errno.h>
#include <limits.h>

#define POLL_FREQ 10

/* Bound the implicit (no-argument) wait so a host that never reaches sync
 * (e.g. a container without CAP_SYS_TIME, where adjtimex() keeps returning
 * TIME_ERROR) cannot loop forever. Explicit `--timeout N` is unaffected.
 * 300 s x 10 polls/s stays well below UINT_MAX and matches systemd's
 * default service timeout behaviour. */
#define DEFAULT_TIMEOUT_SECS 300U

void usage(const char *name)
{
  if (!name)
    name = "wait-time-sync";

  printf("Usage: %s [-t seconds | --timeout seconds]\n", name);
  exit(2);
}

int main(int argc, char** argv)
{
  unsigned timeout = DEFAULT_TIMEOUT_SECS * POLL_FREQ;
  int rc = 0;

  if (argc == 3)
  {
    unsigned long val;
    char *p;

    /* R15: make the comparison result explicit (bugprone-suspicious-string-compare). */
    if (strcmp(argv[1], "-t") != 0 && strcmp(argv[1], "--timeout") != 0)
      usage(argv[0]);
    val = strtoul(argv[2], &p, 0);
    if (*p || val == 0 || val >= UINT_MAX / POLL_FREQ)
      usage(argv[0]);
    timeout = (unsigned)val * POLL_FREQ;
  }
  else if (argc != 1)
    usage(argv[0]);

  for ( ; timeout; --timeout)
  {
    struct timex tx = {};

    rc = adjtimex(&tx);
    if (rc != TIME_ERROR)
      break;
    usleep(1000000U / POLL_FREQ);
  }

  return rc == -1 ? errno : !timeout;
}
