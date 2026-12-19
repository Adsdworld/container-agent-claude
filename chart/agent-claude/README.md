# agent-claude

A Helm chart that runs one `container-agent-claude` agent on Kubernetes: it turns a few values into the
environment variables, the configuration files, the secret, the data volume and the optional backup that the image
expects. Nothing in it is specific to a machine; every choice comes from the values.

## What it creates

| Object | Content |
| --- | --- |
| Deployment | One replica, recreated on change, so two copies never share the data |
| ConfigMap | `config.files` mounted read-only at `/agent/config`, or the one named in `config.existingConfigMap` |
| Secret | `CLAUDE_CODE_OAUTH_TOKENS` (the list joined with commas), `ANTHROPIC_API_KEY`, `secretEnv`, the backup token |
| PersistentVolumeClaim | `/agent/data`, kept when the release is removed |
| Backup (optional) | An init container restores the branch of the instance into the empty volumes, then a sidecar copies them back. The branch holds `agent/data/` and, with the browser, `browser/` (its profile, cookies included) |

The pod restarts when the configuration or the secret changes. With `config.existingConfigMap`, give a name that
changes with the content (a hash suffix) to get the same effect.

## Values

| Value | Default | Description |
| --- | --- | --- |
| `enabled` | `true` | `false` renders nothing: the agent is removed, its volume stays |
| `agent`, `instance` | `agent`, `default` | Name of the agent and of the instance; they name every object and the backup branch |
| `image.repository`, `image.tag`, `image.pullPolicy` | `ghcr.io/adsdworld/container-agent-claude`, `latest`, `Always` | The agent image |
| `skipStartRun` | `false` | `AGENT_SKIP_START_RUN`: `true` sends `1`, no run when the pod starts |
| `timezone`, `model`, `effort`, `interval` | `UTC`, `sonnet`, `medium`, `86400` | `TZ`, `AGENT_MODEL`, `AGENT_EFFORT`, `AGENT_INTERVAL` (`interval: 0` turns the scheduled runs off) |
| `env` | `{}` | Other plain variables |
| `a2a.enabled` | `false` | Adds the [container-agent-to-agent](https://github.com/Adsdworld/container-agent-to-agent) sidecar on the data volume, and a Service `<agent>-<instance>-a2a`: every A2A message becomes a file in the inbox |
| `a2a.image`, `a2a.port`, `a2a.name`, `a2a.description`, `a2a.publicUrl` | `ghcr.io/adsdworld/container-agent-to-agent:latest`, `8080`, the agent name, empty, the Service | `A2A_PORT`, `A2A_NAME`, `A2A_DESCRIPTION`, `A2A_PUBLIC_URL` |
| `a2a.oidc.issuer`, `audience`, `scope`, `requireGroup`, `allowedSubjects`, `jwksUrl` | empty | `A2A_OIDC_*`: validate the JWTs of an OpenID Connect provider such as Authentik. Set `audience`: without it any token of the issuer is accepted |
| `a2a.token` | empty | Static bearer token (`A2A_TOKEN`), kept in the Secret, next to or instead of OIDC |
| `a2a.ingress.host`, `className`, `annotations` | empty | With a host, adds an Ingress to the Service, so that a client outside the cluster (a CI job) can post a message. The bearer token still protects every call |
| `a2a.env`, `a2a.resources` | `{}` | Other variables and resources of the sidecar |
| `claude.tokens` | `[]` | Claude subscription tokens, as many as the instance has |
| `claude.apiKey` | | An API key instead of tokens |
| `claude.tokenMode` | `smart` | `AGENT_TOKEN_MODE`: `smart`, `sequential` or `least-used`, how a run picks one of several tokens from their usage |
| `secretEnv` | `{}` | Other variables that are secrets |
| `config.files` | `{}` | `bible.md` (required), `mcp.json`, `prompt.md`, `environment` |
| `config.existingConfigMap` | | A ConfigMap that already holds those files |
| `storage.className`, `storage.size` | cluster default, `1Gi` | The data volume |
| `backup.enabled` | `false` | Adds the restore init container and the backup sidecar |
| `backup.remoteUrl`, `backup.remoteUser`, `backup.token` | | Where to push, the user name sent with the token, the token |
| `backup.branch` | `<agent>/<instance>` | Branch owned by this instance |
| `backup.interval`, `backup.image` | `300`, `ghcr.io/adsdworld/container-backup:latest` | Seconds between copies, image |
| `securityContext.runAsUser`, `securityContext.runAsGroup`, `securityContext.readOnlyRootFilesystem` | `1000`, `1000`, `false` | The agent runs as this user with no capability and no privilege escalation; the data volume is given to its group (`fsGroup`). `readOnlyRootFilesystem: true` works: `/tmp` is a volume |
| `backup.restoreOwner` | `1000:1000` | Owner of the data a restore writes; must match `securityContext` |
| `resources` | `{}` | Requests and limits of the agent |

A release needs a `bible.md` in `config.files` or a `config.existingConfigMap`; otherwise rendering fails with
a message saying so. Without `claude.tokens` nor `claude.apiKey` the agent is installed and runs nothing: each
run writes in `agent.log` that no token is set. Adding one restarts the pod.

## Try it

```bash
helm template imporver-nas chart/agent-claude -f chart/agent-claude/ci/one-token.yaml
helm template imporver-eseo chart/agent-claude -f chart/agent-claude/ci/three-tokens-backup.yaml
```

## Releases

A git tag `vX.Y.Z` publishes the image as `X.Y.Z`, `X.Y` and `X` (and `main` publishes `latest` and the commit), and the chart as an OCI artifact whose image tag is `X.Y.Z`:

```bash
helm install my-agent oci://ghcr.io/adsdworld/charts/agent-claude --version X.Y.Z
```

The packaged chart is also attached to the GitHub release of the tag.
