"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const {createHmac} = require("node:crypto");
const {once} = require("node:events");
const {admit, requests, protectedPath} = require("./admission.cjs");
const {openQueue} = require("./queue.cjs");
const {serve} = require("./server.cjs");
const config = require("./policy.json");
const name = "Roblox-Scaffold";
const cfg = config.repos[name];
const base = "a".repeat(40), head = "b".repeat(40);
const repo = {id: 1, name, full_name: config.owner + "/" + name, owner: {login: config.owner}};
const request = {repoId: 1, name, installation: 2, pr: 3, head};
const human = (login,id) => ({login,id,type:"User"});
const author = human("author", 4), reviewer = human("reviewer", 5);
const pull = {state:"open", draft:false, number:3, user:author, changed_files:1,
    base:{ref:"source",sha:base,repo}, head:{ref:"topic",sha:head,repo}};
const run = {id: 7, path: ".github/workflows/ci.yml", event: "pull_request", status: "completed",
    conclusion:"success", head_sha:head, head_branch:"topic", repository:repo,
    head_repository:repo, actor:author, run_attempt:1, pull_requests:[{number:3}]};
const check = n => ({name:n,status:"completed",conclusion:"success"});
const approval = {id:10,state:"COMMENTED",body:"/benchmark approve",commit_id:head,user:reviewer,submitted_at:"now"};
const url = p => "https://api.github.com/repos/" + repo.full_name + p;
function fixture(override = {}) {
    const api = {
        url, calls: [],
        async get(p) {
            if (p === "/pulls/3") return override.pull ?? pull;
            if (p.startsWith("/git/ref")) return {object:{sha:override.branch ?? base}};
            if (p.startsWith("/actions/workflows/")) return {workflow_runs:[override.run ?? run]};
            if (p.startsWith("/issues/comments/")) return {issue_url:url("/issues/3"),body:"/benchmark run "+head,user:reviewer};
            if (p.includes("reviewer")) return {role_name:override.reviewerRole ?? "triage",user:reviewer};
            if (p.includes("author")) return {role_name:override.authorRole ?? "triage",user:author};
            throw Error(p);
        },
        async pages(p) {
            if (p.endsWith("/files")) return override.files ?? [{filename:cfg.source}];
            if (p.endsWith("/jobs")) return override.jobs ?? [check("CI Required"),check("Code Warnings")];
            if (p.endsWith("/reviews")) return override.reviews ?? [];
            throw Error(p);
        },
        async write(...args) { this.calls.push(args); return {id:100}; },
    };
    return api;
}
const admitted = {base,head,pr:3,ci:7};
test("automatic requires current approved exact head and both required checks", async () => {
    assert.deepEqual(await admit(fixture(), request, cfg), admitted);
    assert.equal(await admit(fixture({authorRole:"read"}), request, cfg), null);
    assert.deepEqual(await admit(fixture({authorRole:"read",reviews:[approval]}), request, cfg), admitted);
    assert.equal(await admit(fixture({authorRole:"read",reviews:[{...approval,commit_id:base}]}), request, cfg), null);
    assert.equal(await admit(fixture({reviews:[approval,{...approval,id:11,state:"CHANGES_REQUESTED"}]}), request,cfg),null);
    assert.equal(await admit(fixture({jobs:[check("CI Required")]}),request,cfg),null);
    assert.equal(await admit(fixture({run:{...run,head_sha:base}}),request,cfg),null);
});
test("manual requires Write, authentic current-head comment and same safety gate", async () => {
    const manual = {...request,manual:12,requester:5};
    assert.equal(await admit(fixture(),manual,cfg),null);
    assert.deepEqual(await admit(fixture({reviewerRole:"write"}),manual,cfg),admitted);
    assert.equal(await admit(fixture({reviewerRole:"write"}),{...manual,requester:4},cfg),null);
    assert.equal(await admit(fixture({reviewerRole:"write",files:[{filename:cfg.source,
        status:"renamed",previous_filename:".github/workflows/safe.yml"}]}),manual,cfg),null);
});
test("forks, moved source, protected paths and incomplete files fail closed", async () => {
    assert.equal(await admit(fixture({pull:{...pull,head:{...pull.head,repo:{id:42}}}}),request,cfg),null);
    assert.equal(await admit(fixture({branch:head}),request,cfg),null);
    assert.equal(await admit(fixture({files:[]}),request,cfg),null);
    for (const path of [".github/x","config/x","dependencies/x","CODEOWNERS",cfg.harness])
        assert.ok(protectedPath(path,cfg.harness),path);
});
test("durable admission deduplicates jobs and caps daily spend", () => {
    const q = openQueue(":memory:");
    q.enqueue("x",[request],1);q.enqueue("x",[request],2);
    const row = q.next();
    assert.equal(row.request.pr,3);
    q.done(row.key);
    assert.equal(q.next(),undefined);
    assert.equal(q.reserve("first","2026-12-04",4,4),"ok");
    assert.equal(q.reserve("first","2026-12-05",4,4),"duplicate");
    assert.equal(q.reserve("second","2026-12-04",4,4),"budget");
    assert.equal(q.reserve("second","2026-12-05",4,4),"ok");
    q.close();
});
test("signed CI webhook to exact-head check; duplicate delivery does not spend twice", async t => {
    const q = openQueue(":memory:");
    const api = fixture();
    const payload = {action:"completed",repository:repo,installation:{id:2},workflow_run:run};
    assert.deepEqual(requests("workflow_run",payload,config),[request]);
    assert.deepEqual(requests("workflow_run",{...payload,repository:{...repo,owner:{login:"elsewhere"}}},config),[]);
    const raw = JSON.stringify(payload), secret = "test";
    let measured = 0;
    const {server,work} = serve({queue:q,config,secret,tick:60000,client:async()=>api,
        measure:async ({pair})=>{ measured++;assert.deepEqual(pair,admitted);return {state:"regression",summary:"4 paired trials"}; }});
    server.listen(0,"127.0.0.1");await once(server,"listening");
    t.after(()=>{ server.close();q.close(); });
    const deliver = sig => fetch("http://127.0.0.1:"+server.address().port+"/github",{method:"POST",body:raw,
        headers:{"x-github-delivery":"a".repeat(36),"x-github-event":"workflow_run","x-hub-signature-256":sig}});
    assert.equal((await deliver("sha256="+"0".repeat(64))).status,401);
    const sig = "sha256="+createHmac("sha256",secret).update(raw).digest("hex");
    assert.equal((await deliver(sig)).status,202);
    assert.equal((await deliver(sig)).status,202);
    await work(); await work();
    assert.equal(measured,1);
    assert.equal(api.calls[0][2].head_sha,head);
    assert.equal(api.calls[1][2].conclusion,"failure");
});
