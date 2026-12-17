#!/bin/bash
set -euo pipefail

CONFIG=/agent/config
DATA=/agent/data
ENV_FILE=/tmp/agent/agent.env
SCHEDULE="$DATA/crontab"
LOG="$DATA/logs/agent.log"

if [ ! -w "$DATA" ]; then
    echo "$(date -Is) fatal: $DATA is not writable by $(id -un) (uid $(id -u)). The agent runs as uid 1000: chown -R 1000:1000 the volume once, for example docker run --rm -v <volume>:/agent/data alpine chown -R 1000:1000 /agent/data" >&2
    exit 1
fi

mkdir -p /tmp/agent "$HOME" "$DATA/scripts" "$DATA/inbox/done" "$DATA/state" "$DATA/logs/runs" "$DATA/claude"
touch "$LOG"

if [ ! -x "$DATA/venv/bin/python" ]; then
    python3 -m venv --system-site-packages "$DATA/venv"
fi

install -m 600 /dev/null "$ENV_FILE"
for name in $(compgen -e); do
    case "$name" in
        HOME | PWD | OLDPWD | SHLVL | _ | HOSTNAME | TERM) continue ;;
    esac
    printf 'export %s=%q\n' "$name" "${!name}" >> "$ENV_FILE"
done

if [ ! -e "$SCHEDULE" ]; then
    echo '# Jobs of the agent, called through /usr/local/bin/agent-exec' > "$SCHEDULE"
fi
# Runs of the agent are no longer scheduled by cron: drop the old line.
sed -i '\|/usr/local/bin/agent-run|d' "$SCHEDULE"
if supercronic -test "$SCHEDULE" >> "$LOG" 2>&1; then
    cp "$SCHEDULE" /tmp/agent/crontab
else
    echo "$(date -Is) warning: $SCHEDULE is invalid, no job scheduled" >> "$LOG"
    echo '# no job' > /tmp/agent/crontab
fi

# guidelines.md, appended to the system prompt before, became CLAUDE.md.
if [ -s "$DATA/guidelines.md" ]; then
    cat "$DATA/guidelines.md" >> "$DATA/CLAUDE.md"
    rm "$DATA/guidelines.md"
fi

# Each of these folders has its own git history.
for repository in scripts inbox; do
    if [ ! -d "$DATA/$repository/.git" ]; then
        git init -q -b main "$DATA/$repository"
        git -C "$DATA/$repository" config user.name agent
        git -C "$DATA/$repository" config user.email agent@localhost
    fi
done
[ -e "$DATA/scripts/.gitignore" ] || printf '%s\n' __pycache__/ '*.pyc' > "$DATA/scripts/.gitignore"

echo "$(date -Is) container started, image ${AGENT_IMAGE_VERSION:-unknown}, $(claude --version 2>/dev/null | head -1)" | tee -a "$LOG"
interval="${AGENT_INTERVAL:-86400}"
if [[ "$interval" =~ ^-?[0-9]+$ ]] && [ "$interval" -le 0 ]; then
    echo "$(date -Is) AGENT_INTERVAL=$interval: no scheduled run, only the start, the inbox, agent-ask and agent-run" >> "$LOG"
else
    echo "$(date -Is) a run every $interval s" >> "$LOG"
fi
[ -s "$CONFIG/bible.md" ] || echo "$(date -Is) warning: $CONFIG/bible.md is missing or empty, runs will be skipped" >> "$LOG"

/usr/local/bin/agent-scheduler &

tail -n 0 -F "$LOG" &
exec supercronic -quiet /tmp/agent/crontab
