#!/usr/bin/env python3
import json
import os
import hmac
import hashlib
import subprocess
from flask import Flask, request, abort

app = Flask(__name__)

CONFIG_FILE = os.environ.get("CONFIG_FILE", "config.json")

def load_config():
    with open(CONFIG_FILE) as f:
        return json.load(f)

CONFIG = load_config()

def verify(body, header):
    if not header or not header.startswith("sha256="):
        return False
    sig = header.split("=", 1)[1]
    mac = hmac.new(CONFIG["secret"].encode(), body, hashlib.sha256).hexdigest()
    return hmac.compare_digest(mac, sig)

def pull_code():
    repo_dir = CONFIG["repo_dir"]
    branch = CONFIG["branch"]
    try:
        subprocess.run(["git", "fetch", "origin"], cwd=repo_dir, check=True, capture_output=True)
        subprocess.run(["git", "checkout", branch], cwd=repo_dir, check=True, capture_output=True)
        subprocess.run(["git", "pull", "origin", branch], cwd=repo_dir, check=True, capture_output=True)
        return True
    except subprocess.CalledProcessError as e:
        print(f"Pull failed: {e.stderr}")
        return False

def validate():
    repo_dir = CONFIG["repo_dir"]
    prompt_file = CONFIG["prompt_file"]
    validate_script = CONFIG["validate_script"]
    try:
        result = subprocess.run(
            [validate_script, "diff", repo_dir, prompt_file],
            capture_output=True, text=True, timeout=600
        )
        print(result.stdout)
        return result.returncode == 0
    except Exception as e:
        print(f"Validation error: {e}")
        return False

def deploy():
    repo_dir = CONFIG["repo_dir"]
    branch = CONFIG["branch"]
    deploy_script = CONFIG["deploy_script"]
    try:
        subprocess.run([deploy_script, branch, repo_dir], check=True, capture_output=True)
        return True
    except subprocess.CalledProcessError as e:
        print(f"Deploy failed: {e.stderr}")
        return False

@app.route("/webhook", methods=["POST"])
def webhook():
    body = request.get_data()
    if not verify(body, request.headers.get("X-Hub-Signature-256", "")):
        abort(404)
    if request.headers.get("X-GitHub-Event") != "push":
        return json.dumps({"status": "ok"}), 200
    data = request.get_json(silent=True) or {}
    if data.get("ref") != f"refs/heads/{CONFIG['branch']}":
        return json.dumps({"status": "ok"}), 200

    print("=== Pull ===")
    if not pull_code():
        return json.dumps({"status": "failed", "step": "pull"}), 500

    print("=== Validate ===")
    if not validate():
        return json.dumps({"status": "failed", "step": "validation"}), 500

    print("=== Deploy ===")
    if not deploy():
        return json.dumps({"status": "failed", "step": "deploy"}), 500

    try:
        commit = subprocess.check_output(["git", "rev-parse", "--short", "HEAD"], cwd=CONFIG["repo_dir"], text=True).strip()
        message = subprocess.check_output(["git", "log", "-1", "--pretty=%s"], cwd=CONFIG["repo_dir"], text=True).strip()
    except Exception:
        commit, message = "", ""

    print("=== Done ===")
    return json.dumps({"status": "ok", "commit": commit, "message": message}), 200

@app.route("/health", methods=["GET"])
def health():
    return json.dumps({"status": "ok"}), 200

if __name__ == "__main__":
    print("Starting webhook server...")
    print(f"Repo: {CONFIG['repo_dir']} | Branch: {CONFIG['branch']}")
    app.run(host="0.0.0.0", port=int(CONFIG.get("port", 9000)))
