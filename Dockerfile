# CHOY-CHAT — production image
#
# better-sqlite3 is a native module, so the build stage needs a compiler and
# python3. The runtime stage copies only the built node_modules, keeping the
# final image small and free of build tooling.

FROM node:20-bookworm-slim AS build

WORKDIR /app

# Toolchain for better-sqlite3's native addon.
RUN apt-get update \
 && apt-get install -y --no-install-recommends python3 make g++ \
 && rm -rf /var/lib/apt/lists/*

COPY package.json package-lock.json* ./
RUN npm ci --omit=dev || npm install --omit=dev

COPY . .

# ---------------------------------------------------------------------------

FROM node:20-bookworm-slim AS runtime

ENV NODE_ENV=production
WORKDIR /app

# tini reaps zombies and forwards SIGTERM, so the graceful shutdown in
# src/server.js actually runs on redeploy. gosu lets the entrypoint start as
# root (to take ownership of a root-owned volume mount) and then drop to node.
RUN apt-get update \
 && apt-get install -y --no-install-recommends tini gosu \
 && rm -rf /var/lib/apt/lists/*

COPY --from=build /app/node_modules ./node_modules
COPY --from=build /app/package.json ./package.json
COPY --from=build /app/src ./src
COPY --from=build /app/public ./public
COPY --from=build /app/scripts ./scripts

# Entrypoint takes ownership of the mounted volume, then drops to `node`.
COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
RUN chmod +x /usr/local/bin/docker-entrypoint.sh

# Writable locations. Mount a volume at /data to keep the SQLite database and
# uploads across deploys; without one, every redeploy starts from empty.
RUN mkdir -p /data/uploads \
 && chown -R node:node /data

# NOTE: no `USER node` here on purpose. The entrypoint starts as root so it can
# chown a root-owned volume mount, then execs the app as `node` via gosu.

ENV PORT=3000 \
    DATA_DIR=/data \
    DB_PATH=/data/choy-chat.db \
    UPLOAD_DIR=/data/uploads

EXPOSE 3000

HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
  CMD node -e "require('http').get('http://127.0.0.1:'+(process.env.PORT||3000)+'/api/ready',r=>process.exit(r.statusCode===200?0:1)).on('error',()=>process.exit(1))"

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/docker-entrypoint.sh"]
CMD ["node", "src/server.js"]
