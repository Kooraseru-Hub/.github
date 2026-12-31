# CI architecture and operating rules

GitHub Actions is the scheduler. Native workflow entry points live in `.github/workflows/`; project-owned scripts live in `.github/components/`; repository-owned GitHub infrastructure configuration lives in `.github/config/`; reusable implementations live in CI-Packages and the independent Documentation renderer. Do not reintroduce CI-Engine, generated workflows, temporary scheduling branches or a second scheduler.

## Organization policy

The organization's `.github` repository owns the shared workflow lock review and CI verdict policy. Consumer repositories pin the shared workflow to a full commit SHA and keep their own generated `.github/workflows/actions.lock` for their local workflows. CI-Packages follows the same policy as its consumers.

The central updater uses a GitHub App installation scoped to each enrolled repository. Configure `CI_POLICY_APP_CLIENT_ID` and `CI_POLICY_APP_PRIVATE_KEY` in this repository and grant the App Contents, Workflows, and Pull requests write permissions for the enrolled repositories. Enable it with `CI_POLICY_UPDATES_ENABLED=true` after installation and repository enrollment. The updater creates ordinary reviewable PRs and regenerates locks with the official generator. On its hourly run it also repairs generated lockfiles on open, same-repository PR branches when workflow inputs changed. Fork branches use their normal PR validation and lock diagnostics. Set each protected branch to require `CI Required` on the current revision, with PR-only updates and no routine bypass.

`Code Warnings` requires zero non-fixture source warnings from both Code Review and Rules Audit across the proposed tree. Missing diagnostic outputs fail the check. The separate `Code warnings require clearance` ruleset allows an organization administrator to bypass this check through a pull request. Other CI requirements retain their own rules.

### Repository ruleset rollout

On GitHub Free, dispatch **Repository CI rulesets** from this repository's `main` branch. Select `organization-ci` to enforce the merge gate or `code-warnings` to enforce warning clearance. Run `plan` to inspect enrollment and drift, then `apply` to reconcile enrolled repositories. The workflow checks the accepted workflow for the exact required status name before adding the corresponding ruleset.

Configure the `repository-ruleset-administration` environment to allow deployments from `main`. Set `RULESET_APP_CLIENT_ID` and `RULESET_APP_PRIVATE_KEY` there for a dedicated GitHub App installed on the policy's target repositories, with Administration write and Contents read. The workflow scopes each installation token to one repository. This credential is separate from the App that opens policy update PRs.

## Execution and ownership

- `ci.yml` is the PR gate. It calls `validate.yml` and `build.yml`, and its final `CI Required` job reflects their completed results. Never bypass this gate or disguise a failure as success.
- `source.yml` verifies accepted default-branch changes and shared credentials; `publish.yml` controls explicit publication. Keep external writes out of build and validation jobs.
- `review.yml`, `pr-summary.yml`, `preview.yml` and `close.yml` own trusted review and temporary preview lifecycle. Treat PR-produced artifacts as untrusted data. Never execute PR-supplied scripts in credential-bearing jobs.
- Discovery belongs to the owner of an extensible collection. Discover application targets under `hosts/<os>/targets/<arch>/target.json` through the consumer's canonical build entry point. Discover rules under `rules/`, suites under `tests/`, and publication records under the selected GitHub configuration root. Native YAML owns actual job dependencies and permissions, not a second component manifest.
- Keep product-specific code and configuration in the consuming repository. Extract consumer-independent tooling into CI-Packages; pin external actions and source dependencies to reviewed commits. Never hardcode Registry names, asset IDs, topic IDs, benchmark settings or per-project secrets in shared packages.

## Configuration and generated output

- Within `.github/config/`, `targets.toml` owns repository and preview policy, `branches/` owns generated branches, `publishing/` owns publication targets, `issues/` and `projects/` own governance records, `reports/` owns report presentation, and `rulesets/` documents desired protection. The template identity `template.json` belongs to the consumer. Editor and application data stay with their existing owners.
- Readers support a legacy checkout containing only root `config/`. Resolve the configuration root once for an operation. Recognized GitHub records in both layouts are a conflict, even when the record names differ. A present malformed record, symlink or escaping include is an error. Only explicitly optional absent records can be skipped.
- Template updates exclude `.github/config/**` and repository-owned Luau editor shims in `.vscode/config/luau/luau-lsp/**` even when an enclosing directory is managed. The checked-out identity file is writable only for the updater's explicit revision update after the existing authorization and ancestry checks. Preserve managed workflow locking and `CI Required`.
- A product's canonical target entry point under `source/packaging/` performs discovery and validation and is usable without GitHub Actions. CI validates its normalized matrix and orchestrates its declared operations. Legacy `source/hosts/` readers apply only to repositories without host-owned target records. Reject mixed inventories and malformed entries. An explicitly hostless repository yields an empty matrix; a runtime-only architecture does not imply a shipping job.
- Colocate a directly associated schema as `name.schema.json` beside `name.json`. Keep related schema collections at their domain owner and shared definitions at one canonical owner. Document and verify pinned provenance for offline mirrors. Existing schema identity and shape survive relocation. Apply semantic checks for containment, uniqueness and capability relationships after structural validation.
- Author repository Markdown in `content/docs/repository/`, site content in `content/docs/`, DevForum content in `content/devforum/`, and badge descriptors in `content/images/badges/`. Do not edit generated branches directly.
- Write generated products under ignored `build/` and managed tools under `dependencies/managed/`. Keep producers, artifact names and consumer paths in agreement. A configured job with successful prerequisites must finish its checks and report its decision. A cache hit, an unchanged result, or a decision to make no external write is a successful outcome with a reason. A skipped job must trace to a failed prerequisite. Missing, cancelled, and unexplained skipped jobs fail the required merge verdict.
- Organization badge properties and theme live in the organization's `.github/config/` at a single resolved revision. Consumers own badge labels, links and semantic slot selection, not independent color palettes.
- Persistent storage uses the shared storage policy and repository-scoped immutable keys; keep credentials and delivery state outside authored Git history. Verify remote writes before declaring success.

## Trust boundaries and verification

Use job-scoped permissions and `GITHUB_TOKEN` when sufficient. Shared organization credentials are exposed only to selected repositories and intended trusted jobs, preferably protected environments. Forks and ordinary PR builds receive no publishing secrets. Do not log or archive credentials. Missing required authorization blocks the requested publication with an actionable diagnostic; a disabled target is reported as a no-write outcome after validation. Rehearse configured publication on pull requests using staged artifacts and credential-free fixtures. Acquire live credentials only after the accepted revision and its lock pass verification.

Maintain `.github/workflows/actions.lock` when changing action references and keep `dependencies/dependencies.lock` synchronized. Use the dependency loader, preflight, focused tests and the real Actions run. Verify generated documentation, release artifacts and branch output before publishing. Native platform tests cannot be replaced by a successful local emulation. Manage rulesets in GitHub Settings, preserving the `CI Required` check; normal CI has no administrative credential.

Use [gh-actions-lock](https://github.com/github/gh-actions-lock/releases/tag/v0.5.1) from the repository root. Run `gh actions-lock --no-narrow` to update the lock, then `gh actions-lock --verify-local` and `gh actions-lock --verify --no-narrow` for the same dependency checks used by the organization workflow. Keep the resulting changes in the workflow pull request.

Before moving a path, inspect producers, consumers, schema references, imports, editor aliases and tests. Report unverified live previews, storage writes, publication, and skipped targets as such. The editor and CI share rule contracts; keep local setup compatible with Node.js, Git and the declared toolchain.

A package may have zero native host records. In that case the matrix reports an empty inventory, native compile/test jobs complete an explicit empty-inventory result, and release staging continues without downloading nonexistent native artifacts. A malformed present host is an error. Empty package inventories are explicit manifests, not evidence of registry publication.

## Status messages

All CI status messages use the shared organization badge resolver, centered report layout, semantic status slots, real job results and actionable links. Define operation-specific presentation in the selected `reports/` directory; do not duplicate styling in YAML or use Registry-specific content in a generic consumer. Link artifacts only when present and unexpired. Clearly distinguish failures, cancellations, skipped work, rehearsals and confirmed publication. Preserve one CI-owned PR summary, never overwrite a human comment, and never advertise a stale preview as current. Trusted PR feedback runs from the default branch, not the proposed PR revision.
