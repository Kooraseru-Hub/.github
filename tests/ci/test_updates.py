from pathlib import Path
import runpy
import sys
import unittest

sys.path.insert(0, str(Path(".github/scripts").resolve()))
from update_policy import updated_workflow

repair = runpy.run_path(".github/scripts/repair-locks.py")


class UpdateTests(unittest.TestCase):
    def test_policy_updater_changes_only_one_enrolled_pin(self):
        source = "jobs:\n  lock:\n    uses: Kooraseru-Hub/.github/.github/workflows/lock-review.yml@" + "a" * 40 + "\n"
        self.assertEqual(updated_workflow(source, "b" * 40), source.replace("a" * 40, "b" * 40))
        for invalid in ("", source + source):
            with self.assertRaises(ValueError):
                updated_workflow(invalid, "b" * 40)

    def test_repair_never_selects_forks_or_the_default_branch(self):
        select = repair["branch_to_repair"]
        pr = {"headRefName": "topic", "headRefOid": "a" * 40, "isCrossRepository": False}
        self.assertEqual(select(pr, "source"), "topic")
        self.assertIsNone(select({**pr, "isCrossRepository": True}, "source"))
        self.assertIsNone(select({**pr, "headRefName": "source"}, "source"))
        self.assertIsNone(select({**pr, "headRefOid": "bad"}, "source"))
        self.assertIsNone(select({**pr, "headRefName": "automation/ci-policy-test"}, "source"))

    def test_workflow_inputs_include_local_composites_and_the_lock(self):
        match = repair["workflow_input"]
        for path in (".github/workflows/ci.yml", ".github/workflows/actions.lock", "packages/roblox/action.yaml"):
            self.assertTrue(match(path))
        self.assertFalse(match("content/docs/index.yml"))
