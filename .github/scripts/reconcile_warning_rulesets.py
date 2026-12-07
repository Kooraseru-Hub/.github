"""Reconcile reviewed organization policy as repository-level rulesets."""

import base64
import copy
import json
import os
from pathlib import Path
import re
import subprocess


OWNER = "Kooraseru-Hub"
MANIFESTS = {
    name: Path("config/rulesets", name + ".json")
    for name in ("code-warnings", "organization-ci")
}
FIELDS = ("name", "target", "enforcement", "bypass_actors", "conditions", "rules")


def read_manifest(name="code-warnings"):
    return json.loads(MANIFESTS[name].read_text())


def repository_policy(manifest):
    desired = {key: copy.deepcopy(manifest[key]) for key in FIELDS}
    desired["conditions"] = {"ref_name": desired["conditions"]["ref_name"]}
    return desired


def project(policy, desired):
    # GitHub may include repository IDs, timestamps and rule provenance in reads.
    normalized = {key: copy.deepcopy(policy[key]) for key in FIELDS}
    templates = {rule["type"]: rule for rule in desired["rules"]}
    for rule in normalized["rules"]:
        if rule["type"] == "pull_request":
            for key in ("dismissal_restriction", "required_reviewers",
                        "require_extra_approval_for_unattributed_changes"):
                if key not in templates.get(rule["type"], {}).get("parameters", {}):
                    rule.get("parameters", {}).pop(key, None)
    normalized["rules"].sort(key=lambda rule: rule["type"])
    return normalized


def protected_contexts(policy):
    return {
        check["context"]
        for rule in policy["rules"]
        if rule["type"] == "required_status_checks"
        for check in rule["parameters"]["required_status_checks"]
    }


def run_api(method, path, payload=None):
    args = ["gh", "api", "--method", method, path]
    if payload is not None:
        args.extend(["--input", "-"])
    result = subprocess.run(
        args, input=None if payload is None else json.dumps(payload),
        capture_output=True, check=True, text=True, timeout=45,
    )
    return json.loads(result.stdout)


def matching_ruleset(api, repo, name):
    page = 1
    matches = []
    while True:
        rulesets = api("GET", f"{repo}/rulesets?includes_parents=false&per_page=100&page={page}")
        matches.extend(rule for rule in rulesets if rule["name"] == name)
        if len(rulesets) < 100:
            break
        page += 1
    if len(matches) > 1:
        raise ValueError(f"{repo}: several rulesets named {name}")
    if matches:
        return api("GET", f"{repo}/rulesets/{matches[0]['id']}")
    return None


def reconcile(api, name, manifest, apply=False):
    if name not in manifest["conditions"]["repository_name"]["include"]:
        raise ValueError(f"{name}: repository is outside the warning policy or CI policy enrollment")
    repo = f"repos/{OWNER}/{name}"
    desired = repository_policy(manifest)
    # Repository contents returned without a ref come from its default branch.
    # Check enrollment before installing a required context that must be emitted.
    workflow_name = "packages" if name == "CI-Packages" else "ci"
    workflow = api("GET", f"{repo}/contents/.github/workflows/{workflow_name}.yml")
    source = base64.b64decode(workflow["content"]).decode()
    contexts = protected_contexts(desired)
    if any(not re.search(r"^    name: " + re.escape(context) + r"[ \t]*$", source, re.MULTILINE)
           for context in contexts):
        return "awaiting CI enrollment", None

    existing = matching_ruleset(api, repo, desired["name"])
    if existing is not None:
        if project(existing, desired) == project(desired, desired):
            return "already active", existing["id"]
        if (
            existing["target"] != "branch"
            or any(rule["type"] not in {rule["type"] for rule in desired["rules"]} for rule in existing["rules"])
            or not protected_contexts(existing).issubset(contexts)
        ):
            raise ValueError(f"{repo}: a ruleset with the same name owns additional protections")

    action = "create" if existing is None else "update"
    if not apply:
        return f"would {action}", None if existing is None else existing["id"]
    if existing is None:
        saved = api("POST", f"{repo}/rulesets", desired)
    else:
        saved = api("PUT", f"{repo}/rulesets/{existing['id']}", desired)
    verified = api("GET", f"{repo}/rulesets/{saved['id']}")
    if project(verified, desired) != project(desired, desired):
        raise ValueError(f"{repo}: saved ruleset differs from the reviewed policy")
    return "active", verified["id"]


def main():
    if (
        os.environ["GITHUB_REPOSITORY"] != f"{OWNER}/.github"
        or os.environ["GITHUB_REF"] != "refs/heads/main"
    ):
        raise ValueError("Ruleset reconciliation requires the organization's accepted main branch")
    name = os.environ["RULESET_REPOSITORY"]
    mode = os.environ["RULESET_MODE"]
    if mode not in {"plan", "apply"}:
        raise ValueError("Unknown ruleset reconciliation mode")
    outcome, identifier = reconcile(run_api, name, read_manifest(os.environ["RULESET_POLICY"]), apply=mode == "apply")
    message = f"{name}: {outcome}"
    if identifier is not None:
        message += f" · https://github.com/{OWNER}/{name}/settings/rules/{identifier}"
    print(message)
    with Path(os.environ["GITHUB_STEP_SUMMARY"]).open("a") as summary:
        summary.write(message + "\n")


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        raise SystemExit(error.stderr.strip() or f"GitHub API exited {error.returncode}")
