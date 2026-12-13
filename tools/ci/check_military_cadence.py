"""离线核验单次 military_cadence_test.gd 日志；不启动引擎，不合并多次尝试。"""

import argparse
from pathlib import Path
import re

MODES = ("normal", "fast", "slow_display", "busy", "combined")
SUMMARY = "background daily self-sufficiency: "


def verify(log: str) -> str:
    records = []
    for line in log.splitlines():
        line = line.strip()
        if line.startswith(("[FAIL]", "SAVE_PENDING", "SCRIPT ERROR:", "ERROR:", "PKMI_CHECKPOINT_FAILURE", "READ_BOUNDARY_BLOCKED")):
            raise ValueError(line)
        if line.startswith(("MILITARY_CADENCE_", SUMMARY)):
            records.append(line)
    if len(records) != 2 * len(MODES) + 1:
        raise ValueError("必须提供一次完整运行的五组记录及最终断言汇总")
    baseline = None
    for index, mode in enumerate(MODES):
        begin, end = records[2 * index:2 * index + 2]
        match = re.fullmatch(rf"MILITARY_CADENCE_OK {mode} 80 ([0-9a-f]{{64}})", end)
        if begin != f"MILITARY_CADENCE_BEGIN {mode}" or not match:
            raise ValueError(f"{mode} 顺序、天数或摘要错误")
        if baseline is None:
            baseline = match[1]
        elif baseline != match[1]:
            raise ValueError(f"{mode} 与逐日基线不一致")
    if not re.fullmatch(SUMMARY + r"[1-9][0-9]* checks, 0 unexpected failures", records[-1]):
        raise ValueError("缺少成功断言汇总")
    return baseline


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path)
    args = parser.parse_args()
    try:
        digest = verify(args.log.read_text(encoding="utf-8-sig"))
    except (OSError, ValueError) as error:
        parser.error(str(error))
    print(f"军事节奏：5 × 80 日一致，SHA-256 {digest}")
