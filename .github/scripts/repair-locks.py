"""Refresh the generated workflow lock on owned, open pull request branches."""

import json
import os
from pathlib import Path, PurePosixPath
import re
import tempfile

from update_policy import CONSUMERS, run


LOCKFILE = ".github/workflows/actions.lock"
REVISION = re.compile(r"[0-9a-f]{40}")


def workflow_input(name):
    path = PurePosixPath(name)
    return (
        path.parent == PurePosixPath(".github/workflows")
        and path.suffix in {".yml", ".yaml"}
    ) or path.name in {"action.yml", "action.yaml"} or name == LOCKFILE


def branch_to_repair(pr, default):
    branch = pr["headRefName"]
    sha = pr["headRefOid"]
    if (
        pr["isCrossRepository"]
        or branch == default
        or branch.startswith("automation/ci-policy-")
        or not REVISION.fullmatch(sha)
    ):
        return None
    return branch


def main():
    if os.environ["GITHUB_REPOSITORY"] != "Kooraseru-Hub/.github" or os.environ["GITHUB_REF"] != "refs/heads/main":
        raise ValueError("Lock repairs must run from the organization's accepted main branch")
    name = os.environ["CONSUMER"]
    default, _ = CONSUMERS[name]
    repo = f"Kooraseru-Hub/{name}"
    clean_env = {
        **{key: os.environ[key] for key in ("PATH", "HOME") if key in os.environ},
        "GIT_CONFIG_NOSYSTEM": "1",
        "GIT_CONFIG_GLOBAL": "/dev/null",
        "GIT_TERMINAL_PROMPT": "0",
    }
    write_env = {**clean_env, "GH_TOKEN": os.environ["GH_TOKEN"]}
    read_env = {**clean_env, "GH_TOKEN": os.environ["LOCK_READ_TOKEN"]}
    lock = os.environ["ACTION_LOCK_EXE"]
    pulls = json.loads(run(
        ["gh", "pr", "list", "--repo", repo, "--base", default, "--limit", "100",
         "--json", "number,headRefName,headRefOid,isCrossRepository"], env=write_env,
    ))
    repaired = 0
    for pr in pulls:
        branch = branch_to_repair(pr, default)
        if branch is None:
            continue
        revision = pr["headRefOid"]
        with tempfile.TemporaryDirectory() as work:
            origin = f"https://github.com/{repo}.git"
            run(["git", "clone", "--quiet", "--no-checkout", "--branch", default, origin, work], env=clean_env)

            def git(*args, env=clean_env):
                return run(["git", "-c", "core.hooksPath=/dev/null", *args], cwd=work, env=env)

            ref = f"refs/heads/{branch}"
            git("check-ref-format", ref)
            git("fetch", "--no-tags", "origin", f"refs/pull/{int(pr['number'])}/head")
            if git("rev-parse", "FETCH_HEAD") != revision:
                print(f"{repo}#{pr['number']}: revision advanced, retry on the next run")
                continue
            files = git("diff", "--name-only", "-z", "--no-renames", f"origin/{default}...{revision}").split("\0")
            if not any(workflow_input(path) for path in files if path):
                continue
            git("checkout", "--detach", revision)
            run([lock, "--no-narrow"], cwd=work, env=read_env)
            if not Path(work, LOCKFILE).is_file():
                raise ValueError("Lock generator did not produce a lockfile")
            run([lock, "--verify-local"], cwd=work, env=read_env)
            run([lock, "--verify", "--no-narrow"], cwd=work, env=read_env)

            # Stage only the generated artifact. Fail if regeneration would also
            # rewrite a developer's workflow or any other tracked path.
            git("add", "--", LOCKFILE)
            if git("diff", "--name-only"):
                raise ValueError(f"{repo}#{pr['number']}: lock regeneration modified other tracked files")
            if not git("diff", "--cached", "--name-only"):
                continue
            remote = git("ls-remote", "--heads", "origin", ref).split()
            if not remote or remote[0] != revision:
                print(f"{repo}#{pr['number']}: head branch changed, retry on the next run")
                continue
            git(
                "-c", "user.name=Kooraseru Hub Updates",
                "-c", "user.email=updates@users.noreply.github.com",
                "commit", "-m", "ci: regenerate the workflow dependency lock",
            )
            git(
                "-c", "credential.helper=", "-c", "credential.helper=!gh auth git-credential",
                "push", "origin", f"HEAD:{ref}", env=write_env,
            )
            repaired += 1
            print(f"{repo}#{pr['number']}: regenerated workflow lock")

    print(f"{repo}: updated {repaired} pull request lockfile(s)")


if __name__ == "__main__":
    main()
