#!/usr/bin/env bash
# Smoke tests of the image: tests/smoke.sh <image> [commit the image was built from]
set -euo pipefail

image=${1:?usage: tests/smoke.sh <image> [commit]}
commit=${2:-}
dir=$PWD/smoke
started=()
trap '[ "${#started[@]}" -eq 0 ] || docker rm -f "${started[@]}" > /dev/null' EXIT
sudo rm -rf "$dir"

# start <name> [docker options]: a container with an empty data folder, and a
# bible unless NO_BIBLE is set; waits WAIT seconds (10) and shows its output.
start() {
    local name=$1
    shift
    mkdir -p "$dir/$name/config" "$dir/$name/data"
    chmod 777 "$dir/$name/data"
    [ -n "${NO_BIBLE:-}" ] || echo 'Do nothing.' > "$dir/$name/config/bible.md"
    docker run -d --name "$name" "$@" \
        -v "$dir/$name/config:/agent/config:ro" -v "$dir/$name/data:/agent/data" "$image"
    started+=("$name")
    sleep "${WAIT:-10}"
    docker logs "$name"
}
# has <name> <text>: the log of the agent holds the text; hasnt: it does not.
has() { docker exec "$1" grep -q -- "$2" /agent/data/logs/agent.log || { echo "FAIL $1: '$2' is not in the log"; return 1; }; }
hasnt() { ! docker exec "$1" grep -q -- "$2" /agent/data/logs/agent.log || { echo "FAIL $1: '$2' is in the log"; return 1; }; }

echo '== image'
docker run --rm --entrypoint bash "$image" -c '
    set -e
    claude --version
    python3 --version
    python3 -c "import requests, yaml"
    test "$(id -u)" = 1000
    test "$(id -un)" = agent
    ! touch /etc/x 2>/dev/null
    ! touch /usr/local/bin/x 2>/dev/null
    ! touch /root/x 2>/dev/null
    touch /agent/data/x && rm /agent/data/x
    supercronic -version
'

echo '== first start, without a bible'
NO_BIBLE=1 start smoke -e AGENT_INTERVAL=3600
docker exec smoke git -C /agent/data/scripts status --short
docker exec smoke git -C /agent/data/inbox status --short
[ -z "$commit" ] || has smoke "image $commit"
has smoke 'a run every 3600 s'
has smoke 'next run at'
docker exec smoke test -x /agent/data/venv/bin/python
has smoke 'bible.md is missing or empty'

echo '== no token'
start no-token -e AGENT_INTERVAL=3600
has no-token 'run skipped: no Claude token'
has no-token 'next run at'

echo '== hardened run'
start hardened -e AGENT_INTERVAL=3600 \
    --user 1000:1000 --read-only --tmpfs /tmp --cap-drop ALL --security-opt no-new-privileges
has hardened 'next run at'
docker exec hardened pgrep -x supercronic
docker exec hardened bash -c '! touch /etc/x 2>/dev/null && touch /agent/data/x'

echo '== data folder owned by root is refused'
mkdir -p "$dir/rootowned/config" "$dir/rootowned/data"
sudo chown root:root "$dir/rootowned/data"
sudo chmod 755 "$dir/rootowned/data"
if docker run --rm -v "$dir/rootowned/config:/agent/config:ro" -v "$dir/rootowned/data:/agent/data" "$image" 2> "$dir/err.txt"; then
    echo 'FAIL: the container started with a data folder it cannot write'
    exit 1
fi
grep -q 'chown -R 1000:1000' "$dir/err.txt"

echo '== AGENT_SKIP_START_RUN'
start skip-start -e AGENT_INTERVAL=3600 -e AGENT_SKIP_START_RUN=1
has skip-start 'run at start skipped'
has skip-start 'next run at'

echo '== AGENT_INTERVAL=0'
start interval-off -e AGENT_INTERVAL=0
has interval-off 'no scheduled run'
has interval-off 'skipped: no Claude token'
hasnt interval-off 'next run at'

echo '== AGENT_TOKEN_MODE with two tokens whose usage cannot be read'
WAIT=15 start token-mode -e AGENT_INTERVAL=0 -e CLAUDE_CODE_OAUTH_TOKENS=fake-one,fake-two
has token-mode 'usage unreadable'
has token-mode 'user:profile scope'
has token-mode 'AGENT_TOKEN_MODE=smart: token .* first, 2 usable of 2, 2 of them unreadable'
has token-mode 'run started'
hasnt token-mode 'fake-'

echo '== jobs of the crontab get the environment of the container and of config/environment'
mkdir -p "$dir/jobs/config" "$dir/jobs/data"
echo 'FROM_CONFIG=from-the-config-file' > "$dir/jobs/config/environment"
echo '* * * * * /usr/local/bin/agent-exec printenv AGENT_MODEL FROM_CONFIG' > "$dir/jobs/data/crontab"
WAIT=2 start jobs -e AGENT_MODEL=from-the-container
# The job runs at the next minute: wait for its log, 75 seconds at most.
for _ in $(seq 1 75); do docker exec jobs test -s /agent/data/logs/scripts/printenv.log && break; sleep 1; done
docker exec jobs test -s /agent/data/logs/scripts/printenv.log || { echo "FAIL jobs: the job did not run"; docker exec jobs cat /agent/data/logs/agent.log; exit 1; }
docker exec jobs grep -q from-the-container /agent/data/logs/scripts/printenv.log
docker exec jobs grep -q from-the-config-file /agent/data/logs/scripts/printenv.log

echo 'All smoke tests passed'
