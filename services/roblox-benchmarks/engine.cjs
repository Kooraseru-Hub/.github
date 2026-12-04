"use strict";
const {resolve} = require("node:path");
const {mkdtempSync, rmSync} = require("node:fs");
const {tmpdir} = require("node:os");
const {execFile} = require("node:child_process");
const {promisify} = require("node:util");
const {protectedPath, relevant} = require("./admission.cjs");
const exec = promisify(execFile);
const vendor = resolve(__dirname, "vendor");
const authEnv = {PATH: process.env.PATH, HOME: "/nonexistent", GIT_CONFIG_NOSYSTEM: "1",
    GIT_CONFIG_GLOBAL: "/dev/null", GIT_TERMINAL_PROMPT: "0"};

async function engine({owner, repository, settings, pair, key}) {
    const cwd = mkdtempSync(resolve(tmpdir(), "benchmark-"));
    const run = (cmd, args, env, timeout) => exec(cmd, args, {cwd, env, timeout,
        maxBuffer: 2 * 1024 * 1024});
    const git = async (...args) => (await run("git", args, authEnv, 90000)).stdout.trim();
    try {
        await git("init", "--bare", "--quiet");
        await git("fetch", "--quiet", "--depth=1", "--no-tags",
            "https://github.com/" + owner + "/" + repository + ".git",
            "refs/heads/" + settings.branch + ":refs/heads/accepted",
            "refs/pull/" + pair.pr + "/head:refs/heads/candidate");
        if (await git("rev-parse", "refs/heads/accepted") !== pair.base ||
            await git("rev-parse", "refs/heads/candidate") !== pair.head)
            throw Error("Accepted source or PR head changed");
        // Check the actual inputs used in the comparison, not only GitHub's PR diff.
        const differences = (await git("diff", "--name-only", "--no-renames", "-z",
            pair.base, pair.head, "--")).split("\0").filter(Boolean);
        if (differences.some(path => protectedPath(path, settings.harness)) ||
            !differences.some(path => relevant(path, settings.source)))
            throw Error("Benchmark inputs changed or the paired source did not change");
        const {stdout} = await run(process.execPath, [resolve(__dirname, "measure.cjs"),
            vendor, JSON.stringify(settings), JSON.stringify(pair)],
        {...authEnv, ROBLOX_TEST_API_KEY: key}, 52 * 60000);
        return JSON.parse(stdout);
    } finally {
        rmSync(cwd, {recursive: true, force: true});
    }
}
module.exports = {engine};
