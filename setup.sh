#!/usr/bin/env bash
set -euo pipefail

REPO=""
REPO_DIR=""
BRANCH="main"
PROMPT_FILE=""
DEPLOY_SCRIPT=""
SECRET=""
PORT=9000

usage() {
  cat <<USAGE
Usage: $0 --repo org/repo --dir /path/to/dir [options]

Required:
  --repo org/repo           GitHub repo (e.g. myorg/myapp)
  --dir  /path/to/dir       Local checkout path

Optional:
  --branch BRANCH           Branch to deploy (default: main)
  --prompt prompts/backend.txt  Prompt file for Claude (default: prompts/backend.txt)
  --deploy /path/deploy.sh  Deploy script (default: ./deploy.sh)
  --secret SECRET           Webhook secret (auto-generated if omitted)
  --port PORT               Port to listen on (default: 9000)

Example:
  bash setup.sh \\
    --repo myorg/myapp:/var/www/myapp \\
    --branch main \\
    --prompt prompts/backend.txt
USAGE
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo)    REPO="$2";   shift 2 ;;
    --dir)     REPO_DIR="$2"; shift 2 ;;
    --branch)  BRANCH="$2"; shift 2 ;;
    --prompt)  PROMPT_FILE="$2"; shift 2 ;;
    --deploy)  DEPLOY_SCRIPT="$2"; shift 2 ;;
    --secret)  SECRET="$2"; shift 2 ;;
    --port)    PORT="$2";   shift 2 ;;
    -h|--help) usage ;;
    *) echo "Unknown arg: $1"; usage ;;
  esac
done

[[ -z "$REPO" || -z "$REPO_DIR" ]] && usage

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# Defaults
[[ -z "$PROMPT_FILE" ]] && PROMPT_FILE="$SCRIPT_DIR/prompts/backend.txt"
[[ -z "$DEPLOY_SCRIPT" ]] && DEPLOY_SCRIPT="$SCRIPT_DIR/deploy.sh"
[[ -z "$SECRET" ]] && SECRET="$(openssl rand -hex 32)"

# Checks
[[ ! -d "$REPO_DIR/.git" ]] && { echo "Not a git repo: $REPO_DIR"; exit 1; }
[[ ! -f "$PROMPT_FILE" ]]   && { echo "Prompt file not found: $PROMPT_FILE"; exit 1; }
[[ ! -f "$DEPLOY_SCRIPT" ]] && { echo "Deploy script not found: $DEPLOY_SCRIPT"; exit 1; }
chmod +x "$DEPLOY_SCRIPT"

command -v python3 >/dev/null || { echo "python3 not installed"; exit 1; }
python3 -c "import flask" 2>/dev/null || pip3 install --quiet flask

command -v claude >/dev/null && echo "claude CLI: found" || echo "WARNING: claude CLI not found — validation will fail"

# Write config.json
cat > "$SCRIPT_DIR/config.json" <<EOF
{
  "secret": "$SECRET",
  "branch": "$BRANCH",
  "repo": "$REPO",
  "repo_dir": "$REPO_DIR",
  "prompt_file": "$PROMPT_FILE",
  "deploy_script": "$DEPLOY_SCRIPT",
  "validate_script": "$SCRIPT_DIR/validate.sh",
  "port": $PORT
}
EOF

# Stop existing instance
if [[ -f "$SCRIPT_DIR/app.pid" ]]; then
  kill "$(cat "$SCRIPT_DIR/app.pid")" 2>/dev/null || true
  rm -f "$SCRIPT_DIR/app.pid"
fi

# Start server
CONFIG_FILE="$SCRIPT_DIR/config.json" \
  nohup python3 -u "$SCRIPT_DIR/app.py" > "$SCRIPT_DIR/app.log" 2>&1 &
echo $! > "$SCRIPT_DIR/app.pid"

cat <<EOF

Started (pid=$(cat "$SCRIPT_DIR/app.pid"))

  Repo    : $REPO -> $REPO_DIR
  Branch  : $BRANCH
  Prompt  : $PROMPT_FILE
  Deploy  : $DEPLOY_SCRIPT
  Secret  : $SECRET

── GitHub Webhook Settings ──────────────────────────────────────────────────

  Payload URL  : http://YOUR_IP:$PORT/webhook
  Content type : application/json
  Secret       : $SECRET
  Events       : Just the push event

── Commands ──────────────────────────────────────────────────────────────────

  Health : curl http://localhost:$PORT/health
  Logs   : tail -f $SCRIPT_DIR/app.log
  Stop   : kill \$(cat $SCRIPT_DIR/app.pid)

EOF
