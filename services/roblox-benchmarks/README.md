# Org-wide Roblox PR benchmarks

The GitHub App receives events for the organization. This service, not repository workflows, holds the
Roblox credential and starts Open Cloud measurements. Repositories need no benchmark environment, team
token, or copy of the credential. The central policy opts in only Roblox-Scaffold until the live pilot
is verified.

- Automatic: current, same-repository, non-draft PR; exact-head Pull Request CI with both required
  jobs green; Triage+ author who initiated that CI, or Triage+ review for the exact head. A reviewer can
  use an approval or submit a PR review with just `/benchmark approve`. An eligible outstanding
  changes-requested review stops the benchmark.
- Manual: post `/benchmark run FULL_PR_HEAD_SHA` as a PR conversation comment. Write+ is required,
  verified when the request is handled. This waives author/reviewer allowance, not CI, file checks,
  deduplication or quota. Team names are not consulted.
- PRs changing Actions, CI dependencies, configuration, CODEOWNERS or the harness do not run on Roblox.
  Two immutable revisions are read as Git objects, never checked out or executed by the service.
- Each private Roblox task runs both revisions using the accepted harness, with alternating order.
  The pilot allows 16 paired tasks across the service per UTC day, four per distinct comparison.
  Failed or interrupted pairs are charged and not automatically rerun.
- This is a trusted-contributor gate, **not a Luau sandbox**. Scope the Roblox key to the private,
  dedicated benchmark experience only. Do not reuse production credentials or data.

## One-time installation

1. Deploy this directory to an HTTPS container host as **one replica**, with a durable volume at
   `/data`. Build from this directory, expose container port 8080, and probe `GET /healthz`.
   Keep the persistent volume when restarting or the replay ledger and quota will be lost.
2. Create a GitHub App owned by Kooraseru-Hub. Use the HTTPS endpoint `/github` and choose a
   random webhook secret. Subscribe to **Workflow run**, **Pull request review**, and **Issue comment**.
   Repository permissions: Actions read, Checks write, Contents read, Pull requests read,
   Issues read, and default Metadata read. Install it once on the organization. Initially grant
   access to Scaffold only. If desired, install on all repositories once the pilot is accepted;
   non-opted-in repos are ignored before the service requests an installation token.
3. Set `GITHUB_APP_ID`, `GITHUB_APP_PRIVATE_KEY`, `GITHUB_WEBHOOK_SECRET`, and `ROBLOX_API_KEY`
   as host secrets (or set their `_FILE` equivalents). The key needs read access to the private
   benchmark root and the permissions for Luau execution and binary task inputs. Nothing goes
   in consumer Actions secrets. Never paste private keys in chat or commit them here.
4. Open a source-only Scaffold PR. Check the emitted app check includes four same-engine trials.
   Then verify that an exact-head review for a lower-privileged author unblocks the check and
   that a workflow-changing PR does not run on Roblox. Change required-check rules only after
   the pilot passes.

The app posts a dedicated check on the exact candidate commit; no duplicate PR summary comment.
For repositories added later, use each repository's existing accepted branch and trusted harness
in `policy.json`. No service code change should be needed. The pilot's source fetch supports public
repositories; opt-in for private repositories requires a scoped authenticated Git fetch first.

Run the local service tests with `node --test *.test.cjs` (Node 24).
