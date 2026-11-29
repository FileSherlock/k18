"""Keep the publish template's secret-bearing dependencies immutable."""

import re
from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[1]


class PublishTemplatePinTests(unittest.TestCase):
    def test_checkout_actions_use_full_commit_shas(self):
        template = (ROOT / "ci" / "publish.yml").read_text(encoding="utf-8")
        refs = re.findall(r"^\s*- uses: actions/checkout@([0-9a-f]+)\b", template, re.MULTILINE)
        self.assertEqual(len(refs), 2)
        self.assertTrue(all(re.fullmatch(r"[0-9a-f]{40}", ref) for ref in refs), refs)

    def test_k18_checkout_uses_a_full_reviewed_commit_sha(self):
        template = (ROOT / "ci" / "publish.yml").read_text(encoding="utf-8")
        match = re.search(
            r"repository:\s*k18labs/k18\s+"
            r"# Update only through review to a full commit SHA from k18labs/k18\.\s+"
            r"ref:\s*([0-9a-f]+)",
            template,
        )
        self.assertIsNotNone(match)
        self.assertRegex(match.group(1), r"^[0-9a-f]{40}$")

    def test_workflow_actions_use_reviewed_commit_shas(self):
        expected = {
            "actions/checkout": ("d23441a48e516b6c34aea4fa41551a30e30af803", "v6.1.0", 2),
            "actions/upload-artifact": ("cf430e030ddbb5b0abf93d22962f4752f3646cd9", "v7.0.2", 1),
        }
        found = {action: 0 for action in expected}
        for workflow in (ROOT / ".github" / "workflows").glob("*.yml"):
            text = workflow.read_text(encoding="utf-8")
            for action, revision, version in re.findall(
                r"^\s*- uses: (actions/(?:checkout|upload-artifact))@([^\s]+)(?:\s+#\s*(v[0-9.]+))?\s*$",
                text,
                re.MULTILINE,
            ):
                expected_revision, expected_version, _ = expected[action]
                self.assertEqual((revision, version), (expected_revision, expected_version), workflow)
                self.assertRegex(revision, r"^[0-9a-f]{40}$")
                found[action] += 1
        self.assertEqual(found, {action: values[2] for action, values in expected.items()})

    def test_workflow_checkout_does_not_persist_credentials(self):
        for workflow in (ROOT / ".github" / "workflows").glob("*.yml"):
            text = workflow.read_text(encoding="utf-8")
            blocks = re.findall(
                r"(?ms)^\s*- uses: actions/checkout@.*?(?=^\s*- uses:|^\s*- name:|\Z)",
                text,
            )
            for block in blocks:
                self.assertRegex(block, r"(?m)^\s+persist-credentials:\s*false\s*$", workflow)


if __name__ == "__main__":
    unittest.main()
