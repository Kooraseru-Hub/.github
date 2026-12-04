FROM node:24.22.3-bookworm-slim AS base
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates git && rm -rf /var/lib/apt/lists/*
FROM base AS pinned
RUN git init -q /tmp/packages && git -C /tmp/packages fetch -q --depth=1 https://github.com/Kooraseru-Hub/CI-Packages.git cfcecb6358fc7f4100e549ec7585786ce34e1cbb && \
    test "$(git -C /tmp/packages rev-parse FETCH_HEAD)" = cfcecb6358fc7f4100e549ec7585786ce34e1cbb && \
    git init -q /tmp/scaffold && git -C /tmp/scaffold fetch -q --depth=1 https://github.com/Kooraseru-Hub/Roblox-Scaffold.git 2cf6863376dbd21f001e8392a4ef831414ac90ea && \
    test "$(git -C /tmp/scaffold rev-parse FETCH_HEAD)" = 2cf6863376dbd21f001e8392a4ef831414ac90ea && \
    mkdir -p /vendor/scaffold /tmp/src && \
    git -C /tmp/packages archive FETCH_HEAD packages/benchmark packages/roblox | tar -x -C /vendor && \
    git -C /tmp/scaffold archive FETCH_HEAD .github/components/quality/benchmark | tar -x -C /tmp/src && \
    cp /tmp/src/.github/components/quality/benchmark/*.cjs /vendor/scaffold/
FROM base
WORKDIR /srv
COPY --from=pinned /vendor /srv/vendor
COPY *.cjs policy.json ./
RUN mkdir /data && chown node:node /data
USER node
EXPOSE 8080
VOLUME ["/data"]
CMD ["node", "server.cjs"]
