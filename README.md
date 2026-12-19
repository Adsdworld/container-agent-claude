# container-agent-claude

[![Image](https://github.com/Adsdworld/container-agent-claude/actions/workflows/image.yml/badge.svg?branch=main)](https://github.com/Adsdworld/container-agent-claude/actions/workflows/image.yml)
[![License](https://img.shields.io/github/license/Adsdworld/container-agent-claude)](LICENSE)
[![Container image](https://img.shields.io/badge/ghcr.io-container--agent--claude-blue?logo=docker)](https://github.com/Adsdworld/container-agent-claude/pkgs/container/container-agent-claude)
[![Runs as non-root](https://img.shields.io/badge/runs%20as-non--root-brightgreen)](docs/reference.md#security)
[![OpenSSF Best Practices](https://www.bestpractices.dev/projects/18324/badge)](https://www.bestpractices.dev/projects/18324)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/Adsdworld/container-agent-claude/badge)](https://scorecard.dev/viewer/?uri=github.com/Adsdworld/container-agent-claude)

**Run Claude Code as an autonomous agent in a Docker container (or on Kubernetes with the Helm chart), under rules you write.**

*Human over the loop*: you are not in the loop, you stay above it. You write the
rules, the agent does the work, you read what it did and leave it a message when
you want something.

A self-hosted, scheduled, non-root Claude Code agent: one image, one volume, no
server to build. It runs from a Docker command, TrueNAS or a Helm chart.

## What you get

- **An agent that runs by itself**: once a day by default, when the container
  starts, and as soon as you leave it a message.
- **Rules it cannot rewrite**: the *bible* is a Markdown file you mount
  read-only. It becomes the agent's system prompt on every run.
- **An agent that builds its own tools**: it writes scripts, schedules them in
  its own crontab, and a script that meets a case it cannot decide wakes the
  agent with a question.
- **A conversation made of files**: drop `hello.md` in the inbox, and the answer
  is written at the end of the file.
- **Nothing runs as root**: the agent writes in one folder, `/agent/data`, and
  nowhere else. One volume to back up.
- **Several Claude subscriptions**: it picks the one whose week resets first, and
  goes on with the next when one reaches its limit.
- **Everything is traceable**: a line per run, the full transcript of each run,
  and a git history of its scripts and of your messages.

## Quick start

You need Docker and a Claude subscription (or an API key).

**1. Make the folders.** The agent runs as uid 1000 and owns its data folder.

```bash
mkdir -p agent/config agent/data
sudo chown 1000:1000 agent/data
```

**2. Write its rules.** A first bible, as short as you like:

```bash
cat > agent/config/bible.md <<'BIBLE'
# Rules
You look after the folder /agent/data.
On each run, answer every message of your inbox, write one line about what you
did in state/journal.md, then stop.
BIBLE
```

**3. Get a token** with `claude setup-token`, then start the agent:

```bash
docker run -d --name agent \
  -e CLAUDE_CODE_OAUTH_TOKENS=<your token> \
  -e TZ=Europe/Paris \
  -v "$PWD/agent/config:/agent/config:ro" \
  -v "$PWD/agent/data:/agent/data" \
  ghcr.io/adsdworld/container-agent-claude:latest
```

**4. Talk to it.** A message starts a run within a minute:

```bash
docker exec agent bash -c 'echo "Say hello and tell me what you can do." > /agent/data/inbox/hello.md'
docker logs -f agent        # when each run starts and ends
docker exec agent cat /agent/data/inbox/done/hello.md   # once the agent has answered
```

Not on Docker? [`examples/truenas.yaml`](examples/truenas.yaml) is a TrueNAS
custom app, and [`chart/agent-claude`](chart/agent-claude/README.md) is a Helm
chart for Kubernetes.

## How it fits together

```
 you ── bible.md, mcp.json ──▶  /agent/config (read-only)
 you ── a file in inbox/ ────▶  ┌────────────────────────────┐
                                │  agent  (Claude Code)      │ ──▶ your MCP servers
 other agents ──── A2A ──────▶  │  runs: daily, at start,    │
                                │  on a message, on a        │
 its own scripts ── question ─▶ │  question from a script    │
                                └─────────────┬──────────────┘
                                              ▼
                      /agent/data: scripts, notes, logs, transcripts
```

The image is generic: what the agent does is defined by the files you mount, a
bible and, if it needs tools, an `mcp.json`. [`examples/bible.md`](examples/bible.md)
is a complete bible to start from.

## Ecosystem

The agent is one container. These others, each in its own repository, plug into it:

| | What it adds |
|---|---|
| [**container-browser**](https://github.com/Adsdworld/container-browser) | A real Chromium the agent drives over MCP. You sign in once through a web page, and the profile stays. |
| [**container-firewall**](https://github.com/Adsdworld/container-firewall) | Restricts the network of the agent with rules you set, and the agent cannot change them. |
| [**container-backup**](https://github.com/Adsdworld/container-backup) | Keeps a versioned copy of the agent's folders, out of its reach: what was recorded can no longer be changed. |
| [**container-agent-to-agent**](https://github.com/Adsdworld/container-agent-to-agent) | Makes the agent reachable by other agents over the A2A protocol: each message becomes a file in its inbox. |
| **ECS logger** | An MCP server that lets agents and scripts write structured logs in the Elastic Common Schema. |

## Feedback and contributions

- **A bug or an idea:** open an [issue](https://github.com/Adsdworld/container-agent-claude/issues/new/choose). Reports and answers stay public.
- **A change:** see [CONTRIBUTING.md](CONTRIBUTING.md): a pull request, with the checks passing and a test for the new behaviour.
- **A vulnerability:** report it privately, as [SECURITY.md](SECURITY.md) explains.

## Going further

All the details are in the [reference](docs/reference.md):

- [the files of the agent](docs/reference.md#layout) and [its bible](docs/reference.md#the-bible)
- [the schedule](docs/reference.md#schedule), [messages](docs/reference.md#talking-to-the-agent) and [questions from scripts](docs/reference.md#scripts-asking-the-agent)
- [every variable](docs/reference.md#configuration), [several tokens](docs/reference.md#several-claude-tokens) and [MCP servers](docs/reference.md#mcp-servers)
- [history](docs/reference.md#history) and [security](docs/reference.md#security)
- [a fleet of agents on Kubernetes](docs/fleet.md): the `agents`, `agents-data` and `agents-fleet` repositories, with Flux

Ideas and open questions are in the [issues](https://github.com/Adsdworld/container-agent-claude/issues).

## License

[Apache-2.0](LICENSE)
