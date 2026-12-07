import base64
import copy
import runpy
from pathlib import Path
import unittest


script = runpy.run_path(".github/scripts/reconcile_warning_rulesets.py")
reconcile = script["reconcile"]
manifest = script["read_manifest"]()
policy = script["repository_policy"](manifest)
repo = "repos/Kooraseru-Hub/Registry"


class RulesetApi:
    def __init__(self, current=None, enrolled=True):
        self.current = copy.deepcopy(current)
        self.enrolled = enrolled
        self.writes = []

    def __call__(self, method, path, payload=None):
        if path == f"{repo}/contents/.github/workflows/ci.yml":
            name = "Code Warnings" if self.enrolled else "CI Required"
            return {"content": base64.b64encode(f"jobs:\n  check:\n    name: {name}\n".encode()).decode()}
        if method == "GET" and path.startswith(f"{repo}/rulesets?"):
            return [self.current] if self.current else []
        if method == "GET" and path == f"{repo}/rulesets/42":
            return self.current
        if (method, path) in {("POST", f"{repo}/rulesets"), ("PUT", f"{repo}/rulesets/42")}:
            self.writes.append(method)
            self.current = {**copy.deepcopy(payload), "id": 42}
            return self.current
        raise AssertionError((method, path))


class WarningRulesetTests(unittest.TestCase):
    def test_plan_performs_no_writes_and_apply_is_idempotent(self):
        api = RulesetApi()
        self.assertEqual(reconcile(api, "Registry", manifest), ("would create", None))
        self.assertEqual(api.writes, [])
        self.assertEqual(reconcile(api, "Registry", manifest, True), ("active", 42))
        self.assertEqual(reconcile(api, "Registry", manifest, True), ("already active", 42))
        self.assertEqual(api.writes, ["POST"])
        self.assertEqual(api.current["conditions"], {"ref_name": {"include": ["~DEFAULT_BRANCH"], "exclude": []}})
        self.assertEqual(api.current["bypass_actors"], [
            {"actor_type": "OrganizationAdmin", "actor_id": None, "bypass_mode": "pull_request"},
        ])

    def test_drift_updates_the_existing_policy(self):
        api = RulesetApi({**policy, "id": 42, "enforcement": "disabled"})
        self.assertEqual(reconcile(api, "Registry", manifest, True), ("active", 42))
        self.assertEqual(api.writes, ["PUT"])

    def test_unenrolled_repositories_do_not_receive_a_required_check(self):
        api = RulesetApi(enrolled=False)
        self.assertEqual(reconcile(api, "Registry", manifest, True), ("awaiting CI enrollment", None))
        self.assertEqual(api.writes, [])
        with self.assertRaisesRegex(ValueError, "outside the warning policy"):
            reconcile(api, "CI-Packages", manifest, True)

    def test_an_existing_unrelated_protection_is_preserved(self):
        api = RulesetApi({**policy, "id": 42, "rules": [*policy["rules"], {"type": "deletion"}]})
        with self.assertRaisesRegex(ValueError, "additional protections"):
            reconcile(api, "Registry", manifest, True)
        self.assertEqual(api.writes, [])

    def test_required_merge_check_enforces_success_without_a_bypass(self):
        ci_manifest = script["read_manifest"]("organization-ci")
        api = RulesetApi(enrolled=False)  # This fixture emits CI Required.
        self.assertEqual(reconcile(api, "Registry", ci_manifest, True), ("active", 42))
        self.assertEqual(api.current["bypass_actors"], [])
        required = next(rule for rule in api.current["rules"] if rule["type"] == "required_status_checks")
        self.assertEqual(required["parameters"]["required_status_checks"], [
            {"context": "CI Required", "integration_id": 15368},
        ])
        self.assertTrue(required["parameters"]["strict_required_status_checks_policy"])
        self.assertIn("Lekt", ci_manifest["conditions"]["repository_name"]["include"])

    def test_workflow_reuses_organization_app_credentials(self):
        workflow = Path(".github/workflows/repository-rulesets.yml").read_text()
        self.assertIn("client-id: ${{ vars.APP_CLIENT_ID || vars.APP_ID }}", workflow)
        self.assertIn("private-key: ${{ secrets.APP_PRIVATE_KEY }}", workflow)
        self.assertNotIn("RULESET_APP_", workflow)
        self.assertIn("environment: repository-ruleset-administration", workflow)
        self.assertIn("permission-administration: write", workflow)
        self.assertIn("permission-contents: read", workflow)
        self.assertIn("repositories: ${{ matrix.repository }}", workflow)
