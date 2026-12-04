"use strict";
const {join} = require("node:path");
const [vendor, rawSettings, rawPair] = process.argv.slice(2);
async function main() {
    const pairing = require(join(vendor, "scaffold/paired.cjs"));
    const {verdict} = require(join(vendor, "scaffold/policy.cjs"));
    const {openBinary} = require(join(vendor, "packages/benchmark/binary.cjs"));
    const {thresholds, branch, workflow: _workflow, ...input} = JSON.parse(rawSettings);
    const pair = JSON.parse(rawPair);
    const settings = pairing.config({version: 1, ...input, metrics: Object.keys(thresholds)});
    const key = process.env.ROBLOX_TEST_API_KEY;
    delete process.env.ROBLOX_TEST_API_KEY; // Git/encoder child processes do not inherit the key.
    const bytes = pairing.model(settings, pair.base, pair.head, require(join(vendor, "packages/roblox/model.cjs")));
    // Adapter for the pinned GitHub-only transport. The service has already checked
    // the exact accepted ref and PR admission; no request can supply these adapter flags.
    const session = await openBinary({
        env: {ROBLOX_TEST_API_KEY: key, ROBLOX_TEST_CONFIRM: "private-dedicated", GITHUB_ACTIONS: "true",
            CI_DEFAULT_BRANCH: branch, GITHUB_EVENT_NAME: "workflow_dispatch",
            GITHUB_REF: "refs/heads/" + branch, GITHUB_SHA: pair.base},
        destination: settings.destination, version: settings.placeVersion,
        maxTasks: settings.pairs, timeoutMs: 50 * 60000,
    });
    const result = {...pair, ...await pairing.paired(session, bytes, settings)};
    result.verdict = verdict(result.trials, thresholds);
    process.stdout.write(JSON.stringify({state: result.verdict.state, summary: pairing.report(result)}));
}
main().catch(() => { process.stderr.write("Paired Roblox measurement did not complete.\n"); process.exitCode = 1; });
