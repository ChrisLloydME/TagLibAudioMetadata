import importlib.util
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]
GENERATOR = ROOT / "scripts/generate-mapping-matrix.py"


def load_generator():
    spec = importlib.util.spec_from_file_location("generate_mapping_matrix", GENERATOR)
    module = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(module)
    return module


class MappingMatrixCountTests(unittest.TestCase):
    def test_registration_count_counts_each_target_in_one_family(self):
        profiles = [
            {
                "reason": None,
                "targets": {
                    "mp4": [
                        {"preferred": True},
                        {"preferred": False},
                    ]
                }
            },
            {
                "reason": None,
                "targets": {
                    "mp4": [{"preferred": True}],
                    "id3v23": [{"preferred": True}],
                }
            },
        ]
        generator = load_generator()
        family_counts, preferred_counts = generator.target_registration_counts(profiles)
        self.assertEqual(family_counts["mp4"], 3)
        self.assertEqual(family_counts["id3v23"], 1)
        self.assertEqual(sum(family_counts.values()), 4)
        self.assertEqual(preferred_counts["mp4"], 2)
        self.assertEqual(preferred_counts["id3v23"], 1)
        self.assertEqual(sum(preferred_counts.values()), 3)

        with mock.patch.object(generator, "parse_catalog", return_value=("v", "d", profiles)), \
             mock.patch.object(generator, "render_matrix", return_value=""):
            text = generator.render()
        self.assertIn("`4` native target registrations", text)


if __name__ == "__main__":
    unittest.main()
