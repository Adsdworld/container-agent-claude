# container-agent-claude

[![Image](https://github.com/Adsdworld/container-agent-claude/actions/workflows/image.yml/badge.svg?branch=main)](https://github.com/Adsdworld/container-agent-claude/actions/workflows/image.yml)

A standard container that runs an autonomous Claude Code agent at a fixed
interval, once a day by default.

You give it two things: a **bible** (its rules) and its **MCP servers**. It gets
a writable directory where it keeps its own scripts, guidelines and state. The
image is generic: what the agent does is entirely defined by the files you mount.

## What is in the image

- Debian 13 (slim), Python 3 with `pip`, `venv`, `requests` and `yaml`
- `curl`, `wget`, `jq`, `git`, `sqlite3`, `unzip`
- Claude Code, running headless as the unprivileged user `agent` (uid 1000)
- `supercronic`, a cron that needs no root, which starts the agent's own scripts on their schedule

## Layout

```
/agent/config/          mounted read-only, written by you
├── bible.md            the agent's rules, added to its system prompt on every run (required)
├── mcp.json            its MCP servers, in Claude Code's .mcp.json format (optional)
├── environment         variables for the agent and its scripts, as NAME=value lines (optional)
└── prompt.md           replaces the default start-of-run prompt (optional)

/agent/data/            mounted read-write, owned by the agent
├── inbox/              messages you leave for the agent, with their git history;
│                       answered ones go to done/
├── scripts/            programs the agent writes for itself, with their git history
├── CLAUDE.md           guidelines the agent writes for itself, loaded by Claude Code
├── crontab             the schedule of the agent's scripts
├── venv/               Python packages the agent installs with pip
├── state/              whatever it needs to remember between runs
├── claude/             Claude Code's own configuration and sessions
└── logs/               agent.log (one line per run), runs/ (full transcripts)
                        and scripts/ (output of the scheduled scripts)
```

Mounting `/agent/config` read-only is what guarantees the agent can never
rewrite its own rules.

`prompt.md` replaces the default start-of-run prompt, which describes the layout
below and how a run goes. [`examples/prompt.md`](examples/prompt.md) is one to
copy into `/agent/config/prompt.md`; it leaves the rules to the bible.

The bible is the system prompt; `CLAUDE.md` is only the agent's notes, which
Claude Code reads as context. When they disagree, the bible wins. A
`guidelines.md` left by an earlier version of the image is moved into
`CLAUDE.md` when the container starts.

### The bible

`bible.md` is free-form Markdown: the agent receives it as is. A structure
that works well is a mission with ordered objectives, the means the agent has,
what it must never do, a table of "if this, then that" cases, and how it
journals its actions, each statement carrying a stable identifier the agent can
cite. [`examples/bible.md`](examples/bible.md) is a complete one to start from.
A container without a bible starts, but skips every run.

## Schedule

Every time the container starts, the agent runs immediately: restarting the
container is the way to ask it to work now. Set `AGENT_SKIP_START_RUN=1` to
skip that run; messages already in the inbox then still start one. It then runs again every
`AGENT_INTERVAL` seconds, counted from the start of the previous run (86400 by
default, once a day). A run that lasts longer than the interval is followed
immediately by the next one, and two runs never overlap.

Set `AGENT_INTERVAL=0` (or a negative number) to turn the scheduled runs off:
the agent still runs when the container starts, then only works for a message
in the inbox, a question of a script (`agent-ask`) or when you call
`agent-run`.

The schedule of the agent's own scripts lives in `/agent/data/crontab`. The
agent adds lines there, through `agent-exec` so that the scripts get the
container's environment:

```
*/5 8-20 * * * /usr/local/bin/agent-exec /agent/data/scripts/backup-check
```

The output of each job goes to `/agent/data/logs/scripts/<name>.log`, where
`<name>` is the script's file name; each log keeps its last 10000 lines.
The file is reloaded at the end of every run, and when the container starts.
Every job added or removed is written to `agent.log`. A file that is invalid is
not loaded: the previous jobs stay in place. To change it by hand, edit the file
and restart the container.

## Talking to the agent

Leave a file in `/agent/data/inbox/`, for example `wedding.md`:

```
File the photos of the wedding in a "2024/06 Wedding" album, and tag everyone you can recognise.
```

A new message starts a run within a minute, without waiting for the next
scheduled one. The agent does what the message asks, within its bible, which
a message can never change. It writes its answer at the end of the file and
moves the file to `inbox/done/`, so the conversation stays in one place and in
the inbox's git history.

## Scripts asking the agent

A script stays simple: it does one thing and ends. When it meets a case it
cannot decide alone, it asks the agent and ends anyway:

```bash
/usr/local/bin/agent-ask "The backup of 2023/08 failed 3 times: does case C1 apply?"
```

`agent-ask` returns at once. It starts a run of the agent with the question;
the agent investigates and decides: do nothing, act itself, or run the script
that handles the case. Scripts never wait for an answer, so the flow is
script A, then the agent's decision, then script B.

A question asked while a run is active waits for it to end. A script that the
agent runs while answering may ask again, which makes a chain; `agent.log`
shows each one in full:

```
asked run started, chain backup-check > backup-retry: still failing, give up?
```

A chain longer than `AGENT_ASK_MAX_DEPTH` questions is refused, which is what
stops a loop, and so is any question beyond `AGENT_ASK_MAX_PER_DAY` asked runs
in a day.

## History

`scripts/` and `inbox/` each have their own git repository, created on the
first start. Every run commits what changed in them twice: once before the run
starts, for what changed since the previous run, and once at the end. The
scripts' commit at the end of a run gives its status, its transcript and the
cron jobs it added or removed. The agent is also asked to commit each change to
its scripts itself, citing the rule or case that led to it.

```bash
docker exec agent git -C /agent/data/scripts log --stat
docker exec agent git -C /agent/data/inbox log -p
docker exec agent git -C /agent/data/scripts revert <commit>
```

`crontab` and `CLAUDE.md` are not in either repository; the cron jobs added
and removed are in the scripts' commits and in `agent.log`. The agent runs as
root and can rewrite this history: it shows what happened, it is not a proof.

The first line the container writes to `agent.log` and to its own output gives
the commit of the image it runs and the version of Claude Code.

## Configuration

| Variable                  | Default          | Description                                                        |
| ------------------------- | ---------------- | ------------------------------------------------------------------ |
| `CLAUDE_CODE_OAUTH_TOKENS` | none            | Tokens of your Claude subscriptions, created with `claude setup-token`: one, or several separated by commas, spaces or newlines. Without it nor `ANTHROPIC_API_KEY`, the container starts and every run is skipped. When one hits its usage limit (the 5-hour window), the run continues with the next. |
| `AGENT_TOKEN_MODE`        | `smart`          | How a run picks one of several tokens by reading their usage: `smart`, `sequential` or `least-used`. See [Several Claude tokens](#several-claude-tokens). |
| `ANTHROPIC_API_KEY`       | none             | API key, billed per use, instead of the subscription token.        |
| `AGENT_MODEL`             | `sonnet`         | Model used for the runs: an exact model ID, or a Claude Code alias (`haiku`, `sonnet`, `opus`) that follows the newest model of that family. |
| `AGENT_EFFORT`            | `medium`         | Effort level of the runs: `low`, `medium`, `high`, `xhigh` or `max`.        |
| `AGENT_SKIP_START_RUN`    | `0`              | `1` skips the run that happens when the container starts. Messages already in the inbox still start a run. |
| `AGENT_INTERVAL`          | `86400`          | Seconds between the starts of two runs. `0` (or a negative number) turns the scheduled runs off: the agent still runs at start, then only works for the inbox, `agent-ask` and `agent-run`. |
| `AGENT_ASK_MAX_DEPTH`     | `256`            | Longest chain of questions from scripts.                           |
| `AGENT_ASK_MAX_PER_DAY`   | `24`             | Maximum number of runs started by questions in a day.              |
| `AGENT_MAX_TURNS`         | `150`            | Maximum number of turns of one run.                                |
| `AGENT_TIMEOUT`           | `2h`             | Maximum duration of one run.                                       |
| `AGENT_KEEP_DAYS`         | `60`             | Days of run transcripts to keep.                                   |
| `TZ`                      | `UTC`            | Time zone of the schedule and of the logs.                         |

Every other variable you set (API keys for the agent's scripts, hosts, tokens
referenced as `${NAME}` in `mcp.json`) is passed to the agent and its scripts.
Variables can also live in `/agent/config/environment`, one `NAME=value` per
line: the file is read at every run and by `agent-exec`, so API keys for the
agent's scripts can stay in the read-only configuration instead of the app
definition.

### Several Claude tokens

Give `CLAUDE_CODE_OAUTH_TOKENS` a list of tokens, each created with
`claude setup-token`. `CLAUDE_CODE_OAUTH_TOKEN`, for a single token, is no
longer read: put the token in `CLAUDE_CODE_OAUTH_TOKENS`.

Each run reads the usage of the tokens before it starts and picks one from it
(`AGENT_TOKEN_MODE`). A token whose 5-hour usage or weekly usage is at 100 % is
never picked.

- `smart` (the default): the token whose weekly usage resets first, so that the
  usage of a week that is about to be lost is spent before the others. A token
  whose reset date is unknown comes last; on a tie, the first of the list.
- `sequential`: the first token of the list that is under both
  limits. A token is used until it is exhausted, then the next one.
- `least-used`: among the tokens under their 5-hour limit, the one with the
  lowest weekly usage; on a tie, the first of the list.

`agent.log` gives the 5-hour and weekly usage of every token, by fingerprint
and never the token itself, then the one used first. If Claude still answers
with a usage limit, the run starts over from its prompt with the next usable
token; the work already done stays on disk. If every token is exhausted, the
run ends with the last error. A token whose usage cannot be read is still used,
after the tokens that can be read, and `agent.log` says how to read it; the run is
skipped only when every token is at a limit. With a
single token the mode does nothing.

The usage comes from `https://api.anthropic.com/api/oauth/usage`, an endpoint
that Anthropic does not document: it can change or refuse a token without
notice, which is why a token that cannot be read is still used rather than
refused.

#### Creating tokens whose usage can be read

A token created by `claude setup-token` has the scope `user:inference` only. The
usage endpoint needs `user:profile` too and answers `403 permission_error`, so
with such tokens the usage cannot be read: they are still used, in the order of
the list and after the tokens that can be read, so `smart` and `least-used` have
nothing to choose from.
Ask for both scopes when you create them:

1. Run `claude setup-token`; it prints an authorization URL.
2. In that URL, replace `scope=user%3Ainference` by
   `scope=user%3Ainference%20user%3Aprofile`. Change nothing else, and keep the
   terminal open: it holds the secret needed to finish.
3. Open the changed URL, approve, and paste the code it gives back into
   `claude setup-token`.
4. Check the token, with it in an environment variable so that it is not typed
   in a command:

```bash
curl -s https://api.anthropic.com/api/oauth/usage \
  -H "Authorization: Bearer $TOKEN" -H "anthropic-beta: oauth-2025-04-20"
```

The answer holds `five_hour` and `seven_day`, each with a `utilization`.

This is not documented by Anthropic, who could change or refuse it without
notice (see [anthropics/claude-code#22450](https://github.com/anthropics/claude-code/issues/22450)).
Such a token can also read the profile of the account, which a token from
`claude setup-token` alone cannot, and the agent can read every token it is given.

### MCP servers

`mcp.json` uses Claude Code's format. Declare remote servers with
`"type": "http"`: Claude Code speaks HTTP to them directly, so the `npx
mcp-remote` bridge that Claude Desktop needs is not required, and the image
has no Node.js. See [`examples/mcp.json`](examples/mcp.json). The tokens can be
written directly in the file, which is mounted read-only, or referenced as
`${NAME}` and set as environment variables.


## Run

```bash
docker run -d --name agent \
  -e CLAUDE_CODE_OAUTH_TOKENS=... \
  -e TZ=Europe/Paris \
  -v /srv/agent/config:/agent/config:ro \
  -v /srv/agent/data:/agent/data \
  ghcr.io/adsdworld/container-agent-claude:latest
```

[`examples/truenas.yaml`](examples/truenas.yaml) is the same thing as a TrueNAS
custom app.

```bash
docker logs -f agent
```

shows when each run starts and ends. To start a run by hand:

```bash
docker exec agent agent-run
```

## Security

- The agent runs with `--dangerously-skip-permissions`: inside the container it
  does whatever its bible and its judgment allow, without asking. The container
  is the sandbox, so do not mount anything it must not touch, and never the
  Docker socket.
- Nothing in the container runs as root: the agent, its scripts, `supercronic`
  and Claude Code all run as the user `agent` (uid/gid 1000). It owns
  `/agent/data` and cannot write anywhere else: not `/etc`, not `/usr`, not
  `/root`. A write outside `/agent/data` fails at once instead of being lost at
  the next restart, and it cannot install system packages (`pip` installs
  into `/agent/data/venv` and keeps working). Claude Code itself is
  installed read-only in `/opt/claude`. `/agent/config` stays out of its reach
  as long as it is mounted read-only.
- Files it creates in `/agent/data` belong to uid 1000 on the host.
- Everything in the environment, including the Claude token, is readable by the
  agent and its scripts.

Being unprivileged is not being isolated: the agent can still use everything you
give it, namely the network, the files you mount, the tokens and the MCP servers.

### Hardened run

The image works with every restriction Docker offers, which
[`examples/truenas-hardened.yaml`](examples/truenas-hardened.yaml) sets:

```bash
docker run -d --name agent \
  --user 1000:1000 --read-only --tmpfs /tmp \
  --cap-drop ALL --security-opt no-new-privileges \
  -e CLAUDE_CODE_OAUTH_TOKENS=... \
  -v /srv/agent/config:/agent/config:ro \
  -v /srv/agent/data:/agent/data \
  ghcr.io/adsdworld/container-agent-claude:latest
```

The image needs no capability, writes only in `/agent/data` and `/tmp`, and
`--read-only` is compatible. The default seccomp and AppArmor profiles of Docker
apply as they are; the CI runs the container with the options above.

### Upgrading from a version that ran as root

An existing `/agent/data` belongs to root: the container refuses to start and
says so. Give the folder to uid 1000 once:

```bash
docker run --rm -v /srv/agent/data:/agent/data alpine chown -R 1000:1000 /agent/data
```

On Kubernetes, the chart sets `fsGroup` for you. The agent's `crontab` is
read by `supercronic`: the usual five-field lines work, as before.

## License

[Apache-2.0](LICENSE)
