"use strict";
const sha = /^[a-f0-9]{40}$/;
const role = new Map([["triage", 1], ["write", 2], ["maintain", 3], ["admin", 4]]);
const isHuman = user => user?.type === "User" && Number.isSafeInteger(user.id) &&
    /^[a-z0-9][a-z0-9-]{0,38}$/i.test(user.login ?? "");
const protectedPath = (path, harness) => path === harness ||
    /^(?:\.github|config|dependencies)(?:\/|$)|^CODEOWNERS$/i.test(path);
const relevant = (path, source) => path === source || path.startsWith(source + "/");
const green = jobs => ["CI Required", "Code Warnings"].every(name =>
    jobs.filter(job => job.name === name).length === 1 &&
    jobs.some(job => job.name === name && job.status === "completed" && job.conclusion === "success"));
const validPR = (p, repoId, branch) => p?.state === "open" && p.draft === false &&
    p.base?.ref === branch && p.base.repo?.id === repoId && p.head?.repo?.id === repoId &&
    sha.test(p.base.sha) && sha.test(p.head.sha) && p.base.sha !== p.head.sha;
const validRun = (r, p, repoId, workflow, head) => r?.status === "completed" &&
    r.conclusion === "success" && r.event === "pull_request" && r.head_sha === head &&
    r.path === ".github/workflows/" + workflow && r.head_repository?.id === repoId &&
    r.repository?.id === repoId && r.head_branch === p.head.ref &&
    (r.pull_requests?.length ? r.pull_requests.some(pr => pr.number === p.number) :
        r.display_title?.startsWith("PR #" + p.number + " · "));

function roleLookup(api) {
    const cache = new Map();
    return async (user, minimum) => {
        if (!isHuman(user)) return false;
        if (!cache.has(user.id)) {
            const r = await api.get("/collaborators/" + encodeURIComponent(user.login) + "/permission", 404);
            cache.set(user.id, r?.user?.id === user.id ? role.get(r.role_name) : undefined);
        }
        return (cache.get(user.id) ?? 0) >= minimum;
    };
}

function reviewState(reviews) {
    const latest = new Map();
    for (const review of reviews) {
        const state = review.state === "COMMENTED" && review.body?.trim() === "/benchmark approve" ?
            "APPROVED" : review.state;
        if (!["APPROVED", "CHANGES_REQUESTED", "DISMISSED"].includes(state) ||
            !isHuman(review.user) || !Number.isSafeInteger(review.id) || !review.submitted_at) continue;
        if (!latest.has(review.user.id) || latest.get(review.user.id).id < review.id)
            latest.set(review.user.id, {...review, state});
    }
    return [...latest.values()];
}

async function admit(api, request, settings, onBlock = () => {}) {
    const p = await api.get("/pulls/" + request.pr, 404);
    if (!validPR(p, request.repoId, settings.branch) || p.head.sha !== request.head) return null;
    const branch = await api.get("/git/ref/heads/" + encodeURIComponent(settings.branch));
    if (branch.object?.sha !== p.base.sha) return null;
    const allowed = roleLookup(api);
    if (request.manual) {
        const comment = await api.get("/issues/comments/" + request.manual, 404);
        if (!request.requester || !comment || comment.user?.id !== request.requester ||
            comment.issue_url !== api.url("/issues/" + request.pr) ||
            comment.body?.trim() !== "/benchmark run " + p.head.sha || !(await allowed(comment.user, 2))) return null;
    }
    const files = await api.pages("/pulls/" + request.pr + "/files", null, 30);
    if (files.length !== p.changed_files || !files.length ||
        files.some(f => typeof f.filename !== "string" ||
            (f.status === "renamed" && typeof f.previous_filename !== "string"))) return null;
    const paths = files.flatMap(f => [f.filename, f.previous_filename].filter(Boolean));
    if (!paths.some(path => relevant(path, settings.source))) return null;
    if (paths.some(path => protectedPath(path, settings.harness))) {
        onBlock(p, "Accept workflow, configuration, or harness changes on source before benchmarking.");
        return null;
    }

    const list = await api.get("/actions/workflows/" + encodeURIComponent(settings.workflow) +
        "/runs?per_page=100&event=pull_request&head_sha=" + request.head);
    const run = list.workflow_runs.find(r => validRun(r, p, request.repoId, settings.workflow, request.head));
    if (!run || !Number.isSafeInteger(run.run_attempt) || !Number.isSafeInteger(run.id)) return null;
    if (!green(await api.pages("/actions/runs/" + run.id + "/attempts/" + run.run_attempt + "/jobs", "jobs", 5))) return null;
    const reviews = reviewState(await api.pages("/pulls/" + request.pr + "/reviews", null, 20));
    let approved = false;
    for (const review of reviews) {
        if (review.user.id === p.user?.id || !(await allowed(review.user, 1))) continue;
        if (review.state === "CHANGES_REQUESTED") {
            onBlock(p, "A reviewer with Triage or higher requested changes.");
            return null;
        }
        if (review.state === "APPROVED" && review.commit_id === p.head.sha) approved = true;
    }
    if (!request.manual && !approved && (run.actor?.id !== p.user?.id || !(await allowed(run.actor, 1)))) {
        onBlock(p, "This exact PR head needs benchmark approval from a reviewer with Triage or higher.");
        return null;
    }
    return {base: p.base.sha, head: p.head.sha, pr: p.number, ci: run.id};
}

function requests(event, payload, config) {
    const repo = payload.repository;
    if (!Number.isSafeInteger(repo?.id) || repo.owner?.login !== config.owner ||
        !Object.hasOwn(config.repos, repo.name) ||
        repo.full_name !== config.owner + "/" + repo.name ||
        !Number.isSafeInteger(payload.installation?.id)) return [];
    const settings = config.repos[repo.name];
    const create = (pr, head, extra = {}) => Number.isSafeInteger(pr) && pr > 0 && sha.test(head) ?
        [{pr, head, repoId: repo.id, name: repo.name, installation: payload.installation.id, ...extra}] : [];
    if (event === "pull_request_review" && payload.action === "submitted" &&
        payload.pull_request?.head?.sha === payload.review?.commit_id &&
        (payload.review.state?.toUpperCase() === "APPROVED" ||
            payload.review.body?.trim() === "/benchmark approve"))
        return create(payload.pull_request.number, payload.review.commit_id);
    if (event === "workflow_run" && payload.action === "completed") {
        const r = payload.workflow_run;
        if (r?.path !== ".github/workflows/" + settings.workflow || r.event !== "pull_request" ||
            r.conclusion !== "success" || r.head_repository?.id !== repo.id) return [];
        if (r.pull_requests?.length) return r.pull_requests.slice(0, 10).flatMap(pr => create(pr.number, r.head_sha));
        // This supplies a lookup hint only; admission verifies the run and PR from GitHub.
        const pr = /^PR #([1-9]\d*) · /.exec(r.display_title ?? "");
        return pr ? create(Number(pr[1]), r.head_sha) : [];
    }
    if (event === "issue_comment" && payload.action === "created" && payload.issue?.pull_request &&
        isHuman(payload.sender) && payload.comment?.user?.id === payload.sender.id &&
        Number.isSafeInteger(payload.comment.id)) {
        const command = /^\/benchmark run ([a-f0-9]{40})$/.exec(payload.comment.body?.trim() ?? "");
        if (command) return create(payload.issue.number, command[1],
            {manual: payload.comment.id, requester: payload.sender.id});
    }
    return [];
}
module.exports = {admit, requests, protectedPath, relevant, green, validRun, roleLookup, reviewState};
