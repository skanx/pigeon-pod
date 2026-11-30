#!/bin/sh
# Installs or updates bgutil-ytdlp-pot-provider in "script" mode.
#
# The yt-dlp plugin (pip) and the PO token generation script (git + deno) are
# always installed together at the same version, to avoid the version mismatch
# the plugin rejects. The script version is derived from the installed plugin.
#
# Idempotent: safe to run at image build time and periodically (cron), e.g.
#   docker exec pigeon-pod /app/scripts/install-bgutil.sh
set -eu

BGUTIL_HOME="${BGUTIL_HOME:-/root/bgutil-ytdlp-pot-provider}"
BGUTIL_REPO="https://github.com/Brainicism/bgutil-ytdlp-pot-provider.git"
STAGING_DIR="${BGUTIL_HOME}.new"
BACKUP_DIR="${BGUTIL_HOME}.old"
MAX_ATTEMPTS="${BGUTIL_INSTALL_ATTEMPTS:-5}"

cleanup() {
    rm -rf "$STAGING_DIR"
}
trap cleanup EXIT

echo "[bgutil] updating yt-dlp plugin via pip"
pip3 install --no-cache-dir -U bgutil-ytdlp-pot-provider

VERSION=$(python3 -c "import importlib.metadata as m; print(m.version('bgutil-ytdlp-pot-provider'))")
echo "[bgutil] plugin version: $VERSION"

if [ -f "$BGUTIL_HOME/.version" ] && [ "$(cat "$BGUTIL_HOME/.version")" = "$VERSION" ]; then
    echo "[bgutil] script already at version $VERSION, nothing to do"
    exit 0
fi

echo "[bgutil] installing script version $VERSION"
rm -rf "$STAGING_DIR"
git clone --quiet --depth 1 --single-branch --branch "$VERSION" "$BGUTIL_REPO" "$STAGING_DIR"

# Retry dependency install: npm downloads can fail on transient network errors,
# and packages already fetched stay in the deno cache between attempts
attempt=1
until (cd "$STAGING_DIR/server" && deno install --allow-scripts=npm:canvas --frozen); do
    if [ "$attempt" -ge "$MAX_ATTEMPTS" ]; then
        echo "[bgutil] deno install failed after $attempt attempts" >&2
        exit 1
    fi
    echo "[bgutil] deno install failed (attempt $attempt/$MAX_ATTEMPTS), retrying in 5s" >&2
    attempt=$((attempt + 1))
    sleep 5
done

echo "$VERSION" > "$STAGING_DIR/.version"

# Swap directories so a failed install never leaves a broken script in place
rm -rf "$BACKUP_DIR"
if [ -d "$BGUTIL_HOME" ]; then
    mv "$BGUTIL_HOME" "$BACKUP_DIR"
fi
mv "$STAGING_DIR" "$BGUTIL_HOME"
rm -rf "$BACKUP_DIR"

echo "[bgutil] script installed at $BGUTIL_HOME (version $VERSION)"
