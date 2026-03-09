#!/usr/bin/env bash
set -euo pipefail

BRANCH="${1:-main}"
DIR="$2"

cd "$DIR"

echo "Pulling latest code..."
git fetch origin
git checkout "$BRANCH"
git pull origin "$BRANCH"

# Install npm if not available
if ! command -v npm &>/dev/null; then
  echo "Installing Node.js..."
  curl -fsSL https://deb.nodesource.com/setup_lts.x | bash -
  apt-get install -y nodejs
fi

# Install pm2 if not available
if ! command -v pm2 &>/dev/null; then
  echo "Installing pm2..."
  npm install -g pm2
fi

echo "Installing dependencies..."
npm install --production

APP_NAME="$(basename "$DIR")"
echo "Starting/restarting $APP_NAME..."
if pm2 describe "$APP_NAME" &>/dev/null; then
  pm2 restart "$APP_NAME"
else
  pm2 start npm --name "$APP_NAME" -- start
fi

echo "Deployed: $APP_NAME"
