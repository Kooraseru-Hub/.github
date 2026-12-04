"use strict";
const {sign, createHmac, timingSafeEqual} = require("node:crypto");
const host = "https://api.github.com";
const jwtPart = object => Buffer.from(JSON.stringify(object)).toString("base64url");

function authenticate(raw, signature, secret) {
    if (typeof signature !== "string" || !/^sha256=[a-f0-9]{64}$/.test(signature)) return false;
    const actual = Buffer.from(signature.slice(7), "hex");
    const expected = createHmac("sha256", secret).update(raw).digest();
    return timingSafeEqual(actual, expected);
}

function createClient(appId, key, owner, fetchImpl = fetch) {
    async function request(path, token, method = "GET", data, ignore) {
        const res = await fetchImpl(host + path, {
            method, redirect: "error", signal: AbortSignal.timeout(20000),
            headers: {
                authorization: "Bearer " + token, accept: "application/vnd.github+json",
                "x-github-api-version": "2022-11-28", "content-type": "application/json",
            },
            body: data === undefined ? undefined : JSON.stringify(data),
        });
        if (res.status === ignore) return null;
        if (!res.ok) throw Error("GitHub request failed (HTTP " + res.status + ")");
        return res.status === 204 ? null : res.json();
    }

    return async ({repoId, name, installation}) => {
        const now = Math.floor(Date.now() / 1000);
        const message = jwtPart({alg: "RS256", typ: "JWT"}) + "." +
            jwtPart({iss: appId, iat: now - 30, exp: now + 300});
        const jwt = message + "." + sign("RSA-SHA256", Buffer.from(message), key).toString("base64url");
        const token = (await request("/app/installations/" + installation + "/access_tokens", jwt, "POST", {
            repository_ids: [repoId],
            permissions: {actions: "read", checks: "write", contents: "read", pull_requests: "read", issues: "read"},
        }))?.token;
        if (!token) throw Error("GitHub did not issue a scoped installation token");
        const prefix = "/repos/" + owner + "/" + name;
        const get = (p, ignore) => request(prefix + p, token, "GET", undefined, ignore);
        return {
            get, url: path => host + prefix + path,
            write: (path, method, body) => request(prefix + path, token, method, body),
            async pages(path, key, bound) {
                const result = [];
                for (let page = 1; page <= bound; page++) {
                    const data = await get(path + "?per_page=100&page=" + page);
                    const rows = key ? data[key] : data;
                    if (!Array.isArray(rows)) throw Error("Invalid GitHub collection");
                    result.push(...rows);
                    if (rows.length < 100 || key && data.total_count === result.length) return result;
                }
                throw Error("GitHub collection exceeded benchmark policy limit");
            },
        };
    };
}

module.exports = {authenticate, createClient};
