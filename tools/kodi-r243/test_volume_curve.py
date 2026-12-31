#!/usr/bin/env python3
"""R243: Kodi 音量曲线由 60dB 线性改为平方律（50% -> -12dB）的回归校验。"""

import math
import os
import subprocess
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PATCH = os.path.join(
    ROOT,
    "projects",
    "Amlogic-ce",
    "packages",
    "mediacenter",
    "kodi",
    "patches",
    "kodi-123-r243-volume-curve.patch",
)


def added_function(patch_text, name):
    new_lines = []
    in_hunk = False
    for raw in patch_text.splitlines():
        if raw.startswith("@@"):
            in_hunk = True
            continue
        if not in_hunk or raw.startswith("+++") or raw.startswith("---"):
            continue
        if raw.startswith("+") or raw.startswith(" "):
            new_lines.append(raw[1:])
    lines = []
    capturing = False
    depth = 0
    for content in new_lines:
        if not capturing and ("static inline float %s" % name) in content:
            capturing = True
            depth = 0
        if not capturing:
            continue
        lines.append(content)
        depth += content.count("{") - content.count("}")
        if depth == 0 and "}" in content:
            break
    assert lines, "missing added function %s in patch" % name
    return "\n".join(lines)


def run_cpp_checks(percent_fn, percent_inverse_fn):
    harness = r"""
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <limits>

static float GainToScale(float dB)
{
  float val = 0.0f;
  if (dB > -60.0f)
    val = pow(10.0f, dB / 20.0f);
  if (val >= 0.99f)
    val = 1.0f;
  return val;
}

__PERCENT_FN__

__INVERSE_FN__

static void check(bool ok, const char* msg)
{
  if (!ok)
  {
    std::fprintf(stderr, "FAIL: %s\n", msg);
    std::exit(1);
  }
}

int main()
{
  const float expected50 = -12.0411998f;
  const float expected25 = -24.0823997f;
  check(std::fabs(PercentToGain(0.5f) - expected50) < 0.001f, "50% must be -12.04dB");
  check(std::fabs(PercentToGain(0.25f) - expected25) < 0.001f, "25% must be -24.08dB");
  check(std::fabs(PercentToGain(0.1f) - (-40.0f)) < 0.001f, "10% must be -40dB");
  check(PercentToGain(1.0f) == 0.0f, "100% must be 0dB");
  check(PercentToGain(0.0f) == -60.0f, "0% must clamp to -60dB");
  check(PercentToGain(-1.0f) == -60.0f && PercentToGain(2.0f) == 0.0f, "clamp range");
  check(PercentToGain(0.01f) == -60.0f, "1% must clamp to -60dB");

  float prev_db = -61.0f;
  float prev_scale = -1.0f;
  for (int p = 0; p <= 100; ++p)
  {
    const float level = static_cast<float>(p) / 100.0f;
    const float db = PercentToGain(level);
    const float scale = GainToScale(db);
    check(db >= -60.0f && db <= 0.0f, "dB bounds");
    check(db >= prev_db - 1e-6f, "dB monotonic");
    check(scale >= prev_scale - 1e-6f, "scale monotonic");
    prev_db = db;
    prev_scale = scale;
  }

  const float gain50 = GainToScale(PercentToGain(0.5f));
  const float old_gain50 = std::pow(10.0f, -30.0f / 20.0f);
  check(std::fabs(gain50 - 0.25f) < 0.002f, "50% linear gain must be 0.25");
  check(gain50 > old_gain50 * 7.5f, "50% must be >7.5x louder in amplitude than upstream");
  check(GainToScale(PercentToGain(0.25f)) > 0.06f, "25% must remain audible");
  check(GainToScale(PercentToGain(0.0f)) == 0.0f, "0% must be silent");
  check(GainToScale(PercentToGain(1.0f)) == 1.0f, "100% must be unity");

  for (float x = 0.1f; x <= 1.0f + 1e-6f; x += 0.05f)
  {
    const float back = GainToPercent(PercentToGain(x));
    check(std::fabs(back - x) < 1e-4f, "inverse round trip");
  }
  check(GainToPercent(-60.0f) == 0.0f, "inverse -60 -> 0");
  check(GainToPercent(-100.0f) == 0.0f, "inverse clamp low");
  check(GainToPercent(3.0f) == 1.0f, "inverse clamp high");

  const float nan_v = std::numeric_limits<float>::quiet_NaN();
  const float inf_v = std::numeric_limits<float>::infinity();
  check(PercentToGain(nan_v) == -60.0f, "PercentToGain(NaN) must be -60dB");
  check(PercentToGain(inf_v) == -60.0f, "PercentToGain(+Inf) must be -60dB");
  check(PercentToGain(-inf_v) == -60.0f, "PercentToGain(-Inf) must be -60dB");
  check(GainToPercent(nan_v) == 0.0f, "GainToPercent(NaN) must be 0%");
  check(GainToPercent(inf_v) == 1.0f, "GainToPercent(+Inf) must be 100%");
  check(GainToPercent(-inf_v) == 0.0f, "GainToPercent(-Inf) must be 0%");
  check(std::isfinite(GainToPercent(PercentToGain(nan_v))), "NaN round trip finite");
  check(GainToPercent(PercentToGain(nan_v)) == 0.0f, "NaN round trip -> 0%");
  check(GainToPercent(PercentToGain(0.5f)) - 0.5f < 1e-4f, "50% inverse unchanged");
  std::printf(
      "volume curve: 0%%=%.3fdB 25%%=%.3fdB 50%%=%.3fdB (gain %.3f, old %.3f) "
      "100%%=%.3fdB\n",
      PercentToGain(0.0f), PercentToGain(0.25f), PercentToGain(0.5f), gain50,
      old_gain50, PercentToGain(1.0f));
  return 0;
}
"""
    harness = harness.replace("__PERCENT_FN__", percent_fn)
    harness = harness.replace("__INVERSE_FN__", percent_inverse_fn)
    with tempfile.TemporaryDirectory() as tmp:
        src = os.path.join(tmp, "test_volume_curve.cpp")
        exe = os.path.join(tmp, "test_volume_curve")
        with open(src, "w", encoding="utf-8") as fh:
            fh.write(harness)
        subprocess.run(["g++", "-std=c++17", "-O2", "-o", exe, src], check=True)
        out = subprocess.check_output([exe], text=True).strip()
        print(out)


def main():
    patch_text = open(PATCH, encoding="utf-8").read()
    assert "std::clamp(value, 0.0f, 1.0f)" in patch_text
    assert "40.0f * std::log10(level)" in patch_text
    assert "std::pow(10.0f, clamped / 40.0f)" in patch_text
    assert "!std::isfinite(value)" in patch_text
    assert "!std::isfinite(gain)" in patch_text
    assert "-    return (value - 1)*db_range;" in patch_text
    assert not any(
        line.startswith("+") and "(value - 1)*db_range" in line for line in patch_text.splitlines()
    )
    percent_fn = added_function(patch_text, "PercentToGain")
    inverse_fn = added_function(patch_text, "GainToPercent")
    run_cpp_checks(percent_fn, inverse_fn)

    # 数值口径独立核对（与 C++ 同公式）
    assert abs(40.0 * math.log10(0.5) - (-12.0411998)) < 1e-4
    assert abs(10 ** (40.0 * math.log10(0.5) / 20.0) - 0.25) < 1e-9

    cc = open(os.path.join(ROOT, "tools/emby-r146/compile_check_all.sh"), encoding="utf-8").read()
    assert 'P_R243="$PATCH_DIR/kodi-123-r243-volume-curve.patch"' in cc
    assert (
        '"$P_R238" "$P_R243" "$P_R246" "$P_R248_PROBE" "$P_CMV40" "$P_R249" "$P_R251" "$P_R252" "$P_R253"'
        in cc
    )
    assert 'patch -p1 --fuzz=0 --batch < "$ROOT/$P_R243"' in cc
    assert '--patch "$P_R243"' in cc
    assert "三十四个内置补丁" in cc and "三十四补丁全量编译检查" in cc
    assert cc.index("P_R238=") < cc.index("P_R243=") < cc.index("P_CMV40=")

    readme = open(os.path.join(ROOT, "README.md"), encoding="utf-8").read()
    assert "R247" in readme and "R248" in readme and "R243" in readme
    assert "R243_volume_curve.md" in readme
    notes = open(
        os.path.join(
            ROOT,
            "projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta93",
        ),
        encoding="utf-8",
    ).read()
    for token in ("R243", "补丁 123", "平方律", "24 个", "50%"):
        assert token in notes, token
    for doc in ("docs/fix/R243_volume_curve.md", "docs/wb-followup-R243.md"):
        assert os.path.isfile(os.path.join(ROOT, doc)), doc
    print("R243 volume curve assertions OK")


if __name__ == "__main__":
    main()
