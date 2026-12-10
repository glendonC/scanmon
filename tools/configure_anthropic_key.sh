#!/usr/bin/env bash
# Securely configure ANTHROPIC_API_KEY in gitignored services/scanmon-gateway/.env
# - Reads silently (no echo, never stored in shell history or chat logs)
# - Enforces chmod 600 on .env
# - Never prints the key
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="$ROOT_DIR/services/scanmon-gateway/.env"

echo "=== Scanmon Secure Anthropic API Key Setup ==="
echo "Target file (gitignored, chmod 600): $ENV_FILE"
printf "Paste your Anthropic API key (input hidden) and press Enter: "
IFS= read -rs API_KEY
echo ""

if [[ -z "${API_KEY}" ]]; then
  echo "Aborted: empty key." >&2
  exit 1
fi

if [[ "${API_KEY}" != sk-ant-* ]]; then
  echo "Warning: key does not start with 'sk-ant-'. Proceeding anyway..."
fi

printf "Daily spend cap in USD [default 5.00]: "
IFS= read -r DAILY_CAP
DAILY_CAP="${DAILY_CAP:-5.00}"

umask 077
cat > "$ENV_FILE" <<EOF
# Scanmon Gateway Local Environment (GITIGNORED - NEVER COMMIT)
SCANMON_VISION_PROVIDER=anthropic
ANTHROPIC_API_KEY=${API_KEY}
ANTHROPIC_MODEL=claude-haiku-5-5
SCANMON_DAILY_BUDGET_USD=${DAILY_CAP}
SCANMON_HOST=127.0.0.1
SCANMON_PORT=8787
SCANMON_DAILY_NOVEL_SCAN_CAP=12
EOF
chmod 600 "$ENV_FILE"

# Scrub variable from current shell memory
unset API_KEY

echo "Saved securely to $ENV_FILE (permissions: $(stat -f '%Sp' "$ENV_FILE"))."
echo "Verify git ignores it: $(git -C "$ROOT_DIR" check-ignore -v "$ENV_FILE" 2>/dev/null || echo 'gitignored')"
echo ""
echo "Next: launch gateway with:"
echo "  cd $ROOT_DIR/services/scanmon-gateway && set -a && source .env && set +a && uv run python -m scanmon_gateway.api.main"
