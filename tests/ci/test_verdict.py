import json
import os
from pathlib import Path
import subprocess
import unittest


class VerdictTests(unittest.TestCase):
    def verify(self, results, proofs=("build",)):
        action = Path(".github/actions/ci-verdict/action.yml").read_text()
        command = "\n".join(
            line.removeprefix("        ")
            for line in action.split("      run: |\n", 1)[1].splitlines()
        )
        return subprocess.run(
            ["bash", "-e", "-c", command],
            env={
                **os.environ,
                "RESULTS": json.dumps(results),
                "REQUIRED": '["lock","build"]',
                "PROOFS": json.dumps(proofs),
            },
            capture_output=True,
            text=True,
            check=False,
        )

    def test_success_requires_a_positive_proof(self):
        results = {"lock": {"result": "success"}, "build": {
            "result": "success", "outputs": {"verified": "true"}
        }}
        self.assertEqual(self.verify(results).returncode, 0)
        results["build"].pop("outputs")
        self.assertIn("missing completion proof", self.verify(results).stderr)

    def test_incomplete_results_fail(self):
        for status in ("failure", "skipped", "cancelled", "neutral", "missing"):
            with self.subTest(status=status):
                results = {"lock": {"result": "success"}}
                if status != "missing":
                    results["build"] = {"result": status}
                result = self.verify(results)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(f"build: {status}", result.stderr)

    def test_wrong_inventory_fails_even_when_results_are_green(self):
        result = self.verify({
            "lock": {"result": "success"},
            "build": {"result": "success", "outputs": {"verified": "true"}},
            "unexpected": {"result": "success"},
        })
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Expected job IDs", result.stderr)
