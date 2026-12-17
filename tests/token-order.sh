#!/usr/bin/env bash
# The token that a run uses first: tests/token-order.sh <image>
# The usage endpoint and claude are replaced by tests/stubs, so no token is needed.
set -euo pipefail

image=${1:?usage: tests/token-order.sh <image>}
dir=$PWD/smoke/token-order
mkdir -p "$dir/config"
echo 'Do nothing.' > "$dir/config/bible.md"

# run <mode> <tokens>: the agent.log of one run.
run() {
    docker run --rm --entrypoint bash \
        -e "AGENT_TOKEN_MODE=$1" -e "CLAUDE_CODE_OAUTH_TOKENS=$2" \
        -e PATH=/stubs:/usr/local/bin:/usr/bin:/bin \
        -v "$PWD/tests/stubs:/stubs:ro" -v "$dir/config:/agent/config:ro" "$image" -c '
            mkdir -p /tmp/agent /agent/data/state /agent/data/logs/runs
            : > /tmp/agent/crontab
            /usr/local/bin/agent-run > /dev/null 2>&1
            cat /agent/data/logs/agent.log'
}
fingerprint() { printf '%s' "$1" | sha256sum | cut -c1-12; }
# check <what> <mode> <tokens> <log line>
check() {
    local log
    log="$(run "$2" "$3")"
    if ! grep -q -- "$4" <<< "$log"; then
        echo "FAIL $1: '$4' is not in the log:"
        echo "$log"
        exit 1
    fi
    echo "ok: $1"
}

# Names: a resets in 5 days, b in 2 days, c is at its 5 hour limit, bad is unreadable.
a=a_10_80_5 b=b_10_20_2 c=c_100_5_1 bad=bad
list="$a,$b,$c,$bad"

check 'smart: the weekly reset that comes first' smart "$list" "AGENT_TOKEN_MODE=smart: token $(fingerprint $b) first, 3 usable of 4, 1 of them unreadable"
check 'sequential: the order of the list' sequential "$list" "AGENT_TOKEN_MODE=sequential: token $(fingerprint $a) first"
check 'least-used: the lowest weekly usage' least-used "$list" "AGENT_TOKEN_MODE=least-used: token $(fingerprint $b) first"
check 'unreadable tokens come last' smart "$bad,$a" "AGENT_TOKEN_MODE=smart: token $(fingerprint $a) first, 2 usable of 2, 1 of them unreadable"
check 'every token at a limit' smart "$c,e_5_100_1" 'run skipped: every token is at its 5 hour or weekly limit'
check 'an unknown mode' fastest "$a,$b" 'run skipped: AGENT_TOKEN_MODE=fastest is not smart, sequential nor least-used'

echo 'All token order tests passed'
