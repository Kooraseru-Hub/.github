"""Reconcile the organization warning policy as repository-level rulesets."""

import base64
import copy
import json
import os
from pathlib import Path
import re
import subprocess


OWNER = "Kooraseru-Hub"
MANIFEST = Path("config/rulesets/code-warnings.json")
FIELDS = ("name", "target", "enforcement", "bypass_actors", "conditions", "rules")


def read_manifest():
    return json.loads(MANIFEST.read_text())


def repository_policy(manifest):
    desired = {key: copy.deepcopy(manifest[key]) for key in FIELDS}
    desired["conditions"] = {"ref_name": desired["conditions"]["ref_name"]}
    return desired


def project(policy):
    # GitHub may include repository IDs, timestamps and rule provenance in reads.
    return {key: policy[key] for key in FIELDS}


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
        raise ValueError(f"{name}: repository is outside the warning policy")
    repo = f"repos/{OWNER}/{name}"
    desired = repository_policy(manifest)
    # Repository contents returned without a ref come from its default branch.
    # Check enrollment before installing a required context that must be emitted.
    workflow = api("GET", f"{repo}/contents/.github/workflows/ci.yml")
    source = base64.b64decode(workflow["content"]).decode()
    if not re.search(r"^    name: Code Warnings[ \t]*$", source, re.MULTILINE):
        return "awaiting CI enrollment", None

    existing = matching_ruleset(api, repo, desired["name"])
    if existing is not None:
        if project(existing) == desired:
            return "already active", existing["id"]
        if (
            existing["target"] != "branch"
            or any(rule["type"] != "required_status_checks" for rule in existing["rules"])
            or any(
                check["context"] != "Code Warnings"
                for rule in existing["rules"]
                for check in rule["parameters"]["required_status_checks"]
            )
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
    if project(verified) != desired:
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
    outcome, identifier = reconcile(run_api, name, read_manifest(), apply=mode == "apply")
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
