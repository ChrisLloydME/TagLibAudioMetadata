import importlib.util
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = ROOT / ".github/workflows/taglib-binary-release.yml"
CHECKER = ROOT / "scripts/check-commit-messages.py"


def load_checker():
    spec = importlib.util.spec_from_file_location("check_commit_messages", CHECKER)
    module = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(module)
    return module


class ReleaseWorkflowTests(unittest.TestCase):
    def test_manifest_commit_message_satisfies_the_repository_contract(self):
        text = WORKFLOW.read_text(encoding="utf-8")
        match = re.search(
            r'git commit -m "(?P<subject>[^"]+)" \\\n\s+-m "(?P<body>[^"]+)"',
            text,
        )
        self.assertIsNotNone(match, "binary release workflow must emit subject and body")
        subject = match.group("subject")
        body = match.group("body")
        self.assertEqual(subject, "fix: point to published TagLib binary")
        self.assertNotIn("fix(spm)", text)

        checker = load_checker()
        errors, warnings = checker.inspect_message(subject, body, True)
        self.assertEqual(errors, [])
        self.assertEqual(warnings, [])


if __name__ == "__main__":
    unittest.main()
