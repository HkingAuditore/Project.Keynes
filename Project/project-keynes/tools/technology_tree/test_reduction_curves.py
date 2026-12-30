"""Rejection tests for the reduction budget and original unlock graph."""
import json
import unittest

from check_reduction_curves import KEYS, NETWORK, verify


class CurveTests(unittest.TestCase):
    def setUp(self):
        self.data = json.loads(NETWORK.read_bytes())
        self.node = next(n for n in self.data["nodes"]
                         if any(t["stat"] in KEYS for t in n["modifier_terms"]))
        self.term = next(t for t in self.node["modifier_terms"] if t["stat"] in KEYS)

    def test_all_checkpoints(self):
        self.assertEqual(11, len(verify(self.data)))

    def test_duplicate(self):
        self.node["modifier_terms"].append(self.term)
        with self.assertRaisesRegex(ValueError, "repeated"):
            verify(self.data)

    def test_invalid_weight(self):
        for value in (0, -1, 2**-25, float("nan"), 1001):
            with self.subTest(value=value), self.assertRaisesRegex(ValueError, "invalid weight"):
                self.term["reduction_weight"] = value
                verify(self.data)

    def test_era_changed(self):
        self.node["era_id"] = "unknown"
        with self.assertRaisesRegex(ValueError, "graph"):
            verify(self.data)

    def test_self_dependency(self):
        self.node["hard_prerequisite_ids"] = [self.node["id"]]
        with self.assertRaisesRegex(ValueError, "graph"):
            verify(self.data)


if __name__ == "__main__":
    unittest.main()
