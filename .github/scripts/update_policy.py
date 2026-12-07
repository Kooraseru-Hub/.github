"""Open or reuse a reviewed policy pin update for one enrolled repository."""

import json
import os
from pathlib import Path
import re
import subprocess
import tempfile


PIN = re.compile(
    r"(?m)^([ \t]*uses: Kooraseru-Hub/\.github/\.github/workflows/lock-review\.yml@)([0-9a-f]{40})[ \t]*$"
)
CONSUMERS = {
    "CI-Packages": ("main", ".github/workflows/packages.yml"),
    "Template": ("source", ".github/workflows/ci.yml"),
    "Roblox-Scaffold": ("source", ".github/workflows/ci.yml"),
    "Registry": ("source", ".github/workflows/ci.yml"),
    "Networker": ("source", ".github/workflows/ci.yml"),
    "Lekt": ("source", ".github/workflows/ci.yml"),
}


def updated_workflow(source, revision):
    if len(PIN.findall(source)) != 1:
        raise ValueError("Expected exactly one enrolled policy workflow pin")
    return PIN.sub(lambda match: match[1] + revision, source)


def run(args, *, cwd=None, env=None):
    result = subprocess.run(
        args, cwd=cwd, env=env, check=True, text=True,
        stdout=subprocess.PIPE, timeout=150,
    )
    return result.stdout.strip()


def main():
    name = os.environ["CONSUMER"]
    default, workflow = CONSUMERS[name]
    repo = f"Kooraseru-Hub/{name}"
    origin = f"https://github.com/{repo}.git"
    revision = os.environ["GITHUB_SHA"]
    if (
        os.environ["GITHUB_REPOSITORY"] != "Kooraseru-Hub/.github"
        or os.environ["GITHUB_REF"] != "refs/heads/main"
        or not re.fullmatch(r"[0-9a-f]{40}", revision)
    ):
        raise ValueError("Policy updates must run from the organization's accepted main branch")

    clean_env = {
        **{key: os.environ[key] for key in ("PATH", "HOME") if key in os.environ},
        "GIT_CONFIG_NOSYSTEM": "1",
        "GIT_CONFIG_GLOBAL": "/dev/null",
        "GIT_TERMINAL_PROMPT": "0",
    }
    write_env = {**clean_env, "GH_TOKEN": os.environ["GH_TOKEN"]}
    read_env = {**clean_env, "GH_TOKEN": os.environ["LOCK_READ_TOKEN"]}
    current_policy = run(
        ["git", "ls-remote", "https://github.com/Kooraseru-Hub/.github.git", "refs/heads/main"],
        env=clean_env,
    ).split()[0]
    if current_policy != revision:
        raise ValueError("Policy advanced while this run was queued")

    with tempfile.TemporaryDirectory() as work:
        run(["git", "clone", "--quiet", "--branch", default, "--single-branch", origin, work], env=clean_env)

        def git(*args, env=clean_env):
            return run(["git", "-c", "core.hooksPath=/dev/null", *args], cwd=work, env=env)

        path = Path(work, workflow)
        old = path.read_text()
        if not PIN.search(old):
            print(f"{name}: policy adoption is awaiting its initial merge")
            return
        new = updated_workflow(old, revision)
        if new == old:
            print(f"{name}: policy pin already current")
            return

        base = git("rev-parse", "HEAD")
        path.write_text(new)
        lock = os.environ["ACTION_LOCK_EXE"]
        for options in (["--no-narrow"], ["--verify-local"], ["--verify", "--no-narrow"]):
            run([lock, *options], cwd=work, env=read_env)

        branch = f"automation/ci-policy-{revision[:12]}-{base[:12]}"
        git("add", "--", workflow, ".github/workflows/actions.lock")
        tree = git("write-tree")
        remotes = git("ls-remote", "--heads", "origin", f"refs/heads/{branch}").split()
        if remotes:
            git("fetch", "--no-tags", "origin", f"refs/heads/{branch}")
            if git("rev-parse", "FETCH_HEAD^{tree}") != tree or git("rev-parse", "FETCH_HEAD^") != base:
                raise ValueError(f"Existing branch {branch} has different changes")
        else:
            git(
                "-c", "user.name=Kooraseru Hub Updates", "-c",
                "user.email=updates@users.noreply.github.com",
                "commit", "--message", f"ci: adopt organization policy {revision[:12]}",
            )
            git(
                "-c", "credential.helper=", "-c", "credential.helper=!gh auth git-credential",
                "push", "origin", f"HEAD:refs/heads/{branch}", env=write_env,
            )

        requests = json.loads(run(
            ["gh", "pr", "list", "--repo", repo, "--head", branch, "--base", default,
             "--state", "open", "--json", "url"], env=write_env,
        ))
        if requests:
            print(requests[0]["url"])
        else:
            print(run(
                ["gh", "pr", "create", "--repo", repo, "--head", branch, "--base", default,
                 "--title", f"ci: adopt organization policy {revision[:12]}",
                 "--body", f"Adopt Kooraseru-Hub/.github@{revision} and regenerate the workflow lock. "
                           "This update requires the consumer's normal CI and publication rehearsal."],
                env=write_env,
            ))


if __name__ == "__main__":
    main()
