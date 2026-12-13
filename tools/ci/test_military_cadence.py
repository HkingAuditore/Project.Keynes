"""仅验证日志门禁，不冒充真实的军事回放。"""

import unittest

from check_military_cadence import verify


class CadenceLogTest(unittest.TestCase):
    def test_complete_run_and_rejections(self):
        digest = "a" * 64
        log = "".join(
            f"MILITARY_CADENCE_BEGIN {mode}\nMILITARY_CADENCE_OK {mode} 80 {digest}\n"
            for mode in ("normal", "fast", "slow_display", "busy", "combined")
        ) + "background daily self-sufficiency: 5000 checks, 0 unexpected failures\n"
        self.assertEqual(verify(log), digest)
        for bad in ("", log + log, log.split("MILITARY_CADENCE_BEGIN busy")[0],
                    log.replace("busy", "fast"), log.replace("80 ", "79 ", 1),
                    log.replace(digest, "b" * 64, 1), log.replace(digest, "X" * 64),
                    log.replace("0 unexpected", "1 unexpected"), log.replace("5000", "0"),
                    "READ_BOUNDARY_BLOCKED day=21\n" + log, "PKMI_CHECKPOINT_FAILURE day=20\n" + log,
                    log + "[FAIL] partial sample\n", log + "SAVE_PENDING day=4\n",
                    log + "SCRIPT ERROR: invalid call\n", log + "ERROR: fatal\n"):
            with self.subTest(log=bad), self.assertRaises(ValueError):
                verify(bad)


if __name__ == "__main__":
    unittest.main()
