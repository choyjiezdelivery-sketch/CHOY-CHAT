#!/bin/sh
# CHOY-CHAT container entrypoint.
#
# Why this exists: Fly.io (and most container hosts) mount a volume as
# root:root. The app runs as the unprivileged `node` user, so without this
# step it cannot create /data/choy-chat.db and dies on boot with
# SQLITE_CANTOPEN. We start as root, take ownership of the data directory,
# then drop privileges before exec'ing the real command.
#
# `exec gosu` replaces this shell with the node process, so PID 1 stays tini
# and SIGTERM reaches the app's graceful-shutdown handler.

set -e

DATA_DIR="${DATA_DIR:-/data}"

if [ "$(id -u)" = "0" ]; then
  if [ -d "$DATA_DIR" ]; then
    # Only chown when needed; a large uploads dir would otherwise be walked
    # on every boot.
    owner="$(stat -c '%U:%G' "$DATA_DIR" 2>/dev/null || echo '')"
    if [ "$owner" != "node:node" ]; then
      echo "[entrypoint] taking ownership of $DATA_DIR (was $owner)"
      chown -R node:node "$DATA_DIR" 2>/dev/null || \
        echo "[entrypoint] WARN: could not chown $DATA_DIR — is it a read-only mount?"
    fi
  else
    echo "[entrypoint] WARN: $DATA_DIR does not exist — no volume mounted?"
  fi

  # Make sure the uploads subdirectory exists and is writable.
  if [ -d "$DATA_DIR" ]; then
    mkdir -p "$DATA_DIR/uploads" 2>/dev/null || true
    chown node:node "$DATA_DIR/uploads" 2>/dev/null || true
  fi

  exec gosu node "$@"
fi

# Already running as non-root (e.g. `docker run --user`): just run.
exec "$@"
