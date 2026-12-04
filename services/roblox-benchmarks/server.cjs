"use strict";
const {createServer} = require("node:http");
const {readFileSync} = require("node:fs");
const {admit, requests} = require("./admission.cjs");
const {authenticate, createClient} = require("./github.cjs");
const {openQueue} = require("./queue.cjs");
const {engine} = require("./engine.cjs");
const policy = require("./policy.json");
const checkName = "Roblox engine benchmark";
const maxDelivery = 2 * 1024 * 1024;

function serve({queue, config, secret, client, measure, reportError, tick = 1000}) {
    const server = createServer(async (req, res) => {
        const send = code => { res.writeHead(code).end(); };
        if (req.method === "GET" && req.url === "/healthz") return send(204);
        if (req.method !== "POST" || req.url !== "/github") return send(404);
        const signature = req.headers["x-hub-signature-256"];
        const delivery = req.headers["x-github-delivery"];
        if (typeof delivery !== "string" || !/^[a-f0-9-]{36}$/i.test(delivery) ||
            typeof signature !== "string") return send(401);
        const chunks = [];
        let size = 0;
        try {
            for await (const chunk of req) {
                size += chunk.length;
                if (size > maxDelivery) return;
                chunks.push(chunk);
            }
            const raw = Buffer.concat(chunks);
            if (!authenticate(raw, signature, secret)) return send(401);
            let parsed;
            try { parsed = JSON.parse(raw); } catch { return send(400); }
            if (!parsed || typeof parsed !== "object") return send(400);
            queue.enqueue(delivery, requests(req.headers["x-github-event"], parsed, config));
            send(202);
        } catch { if (!res.headersSent) send(503); }
    });
    let busy = false;
    const update = (api, id, conclusion, summary) => api.write("/check-runs/" + id, "PATCH", {
        status: "completed", conclusion, output: {title: checkName, summary},
    });
    async function work() {
        if (busy) return;
        busy = true;
        let row;
        try {
            row = queue.next();
            if (!row) return;
            const r = row.request;
            if (!Object.hasOwn(config.repos, r.name)) { queue.done(row.key); return; }
            const settings = config.repos[r.name];
            const api = await client(r);
            async function notice(head, detail) {
                const key = [r.repoId, r.pr, head].join(":");
                if (queue.notice(key) === detail) return;
                await api.write("/check-runs", "POST", {name: checkName, head_sha: head,
                    status: "completed", conclusion: "neutral", output: {title: "Blocked", summary: detail}});
                queue.note(key, detail);
            }
            let block;
            const pair = await admit(api, r, settings, (p, detail) => { block = [p.head.sha, detail]; });
            if (!pair) {
                if (block) await notice(...block);
                queue.done(row.key);
                return;
            }
            const key = [r.repoId, pair.pr, pair.base, pair.head].join(":");
            const pending = queue.reserved(key);
            if (pending) {
                if (pending.check_id) await update(api, pending.check_id, "neutral",
                    "The benchmark service was interrupted. No additional Roblox budget was spent.");
                queue.finish(key);
                queue.done(row.key);
                return;
            }
            const day = new Date().toISOString().slice(0, 10);
            const reservation = queue.reserve(key, day, settings.pairs, config.dailyPairs);
            if (reservation !== "ok") {
                if (reservation === "budget") await notice(pair.head, "The organization’s daily Roblox benchmark budget is spent.");
                queue.done(row.key);
                return;
            }
            const check = await api.write("/check-runs", "POST", {name: checkName,
                head_sha: pair.head, external_id: key, status: "in_progress"});
            if (!Number.isSafeInteger(check.id)) throw Error("Missing GitHub check ID");
            queue.setCheck(key, check.id);
            let result = {state: "inconclusive", summary: "The exact PR or accepted source changed before measurement."};
            const current = await admit(api, r, settings);
            if (current && current.base === pair.base) {
                try {
                    result = await measure({owner: config.owner, repository: r.name, settings, pair});
                } catch {
                    result = {state: "inconclusive",
                        summary: "Roblox did not return a complete paired measurement. No pass was recorded."};
                }
            }
            const latest = await api.get("/pulls/" + pair.pr, 404);
            if (latest?.state !== "open" || latest.head?.sha !== pair.head || latest.base?.sha !== pair.base)
                result = {state: "inconclusive", summary: "The PR or accepted source changed during measurement."};
            const conclusion = result.state === "pass" ? "success" :
                result.state === "regression" ? "failure" : "neutral";
            await update(api, check.id, conclusion, result.summary);
            queue.finish(key);
            queue.done(row.key);
        } catch {
            if (row) queue.retry(row);
            reportError?.();
        } finally { busy = false; }
    }
    const timer = setInterval(work, tick);
    server.on("close", () => clearInterval(timer));
    server.requestTimeout = 15000;
    return {server, work};
}

function readSecret(name) {
    if (process.env[name + "_FILE"]) return readFileSync(process.env[name + "_FILE"], "utf8").trim();
    if (process.env[name]) return process.env[name];
    throw Error("Missing " + name);
}

if (require.main === module) {
    const secret = readSecret("GITHUB_WEBHOOK_SECRET");
    const client = createClient(readSecret("GITHUB_APP_ID"), readSecret("GITHUB_APP_PRIVATE_KEY"), policy.owner);
    const key = readSecret("ROBLOX_API_KEY");
    const queue = openQueue(process.env.BENCHMARK_DB ?? "/data/benchmark.sqlite");
    const {server} = serve({queue, config: policy, secret, client,
        measure: args => engine({...args, key}),
        reportError: () => console.error("Benchmark intake or GitHub reporting failed; retry policy applied.")});
    setInterval(() => queue.prune(Date.now()), 3600000).unref();
    server.listen(Number(process.env.PORT ?? 8080), "0.0.0.0");
}
module.exports = {serve};
