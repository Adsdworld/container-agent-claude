# Run a fleet of agents on Kubernetes

One agent is one container, and the [Helm chart](../chart/agent-claude/README.md) runs it on Kubernetes. A *fleet* is
many agents, on one or several machines, kept in step with a Git repository. This page describes one way to build it,
the one the maintainers use. It is one method among others: you can as well `helm install` each agent by hand, use
Argo CD instead of Flux, or run Docker Compose files. Take what helps.

The idea is **GitOps**: Git says what runs, and the cluster follows. To deploy an agent, you merge a change; nobody
pushes anything to the cluster.

## Three repositories

Each answers one question, and each changes at its own pace.

| Repository | Answers | Who writes to it |
|---|---|---|
| `agents` | What is each agent? Its bible, its MCP servers, its skills. | You |
| `agents-data` | What does each agent remember? A copy of its data. | The agents, through the backup sidecar |
| `agents-fleet` | Which agent runs on which machine, with which model and which secrets? | You |

Keep all three **private**: the data of an agent can hold anything it saw, and the fleet holds the secrets (encrypted).

```
 agents ───────────────┐                      ┌──▶ agent A  ──backup──▶ agents-data (branch A/<instance>)
 (what an agent is)    ├──▶ Flux in the k3s ──┤
 agents-fleet ─────────┘    of a machine      └──▶ agent B  ──backup──▶ agents-data (branch B/<instance>)
 (what runs here)
```

## `agents`: the catalogue

One directory per agent, with what the agent receives on `/agent/config` (see the [reference](reference.md#layout)):

```
<agent>/
  bible.md              its rules (required)
  mcp.json              its MCP servers, with ${VARIABLES} only, never a value
  prompt.md             replaces the default start-of-run prompt
  skills/<skill>/...    its skills
  environment.example   the names of its variables, without their values
  kustomization.yaml    turns these files into the ConfigMap <agent>-config
```

The `kustomization.yaml` builds the ConfigMap that the chart mounts. A file kept in a sub-directory is given a key whose
slashes are written `__`; the chart puts the slashes back when it copies the files:

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
configMapGenerator:
  - name: <agent>-config
    options:
      disableNameSuffixHash: true
    files:
      - bible.md
      - mcp.json
      - skills__contacts__SKILL.md=skills/contacts/SKILL.md
```

The real `environment` file (tokens, passwords) never enters this repository: it is a secret of the fleet.

## `agents-data`: the memory

The chart can run the [backup](https://github.com/Adsdworld/container-backup) sidecar (`backup.enabled`). It copies the
data of the agent, and its browser profile if it has one, to **one branch of this repository per agent and instance**:
`<agent>/<instance>`. When the pod starts, an init container restores that branch into the empty volume, so an agent
survives the loss of its volume, and moves from a machine to another by changing the instance.

- The backup records everything it finds, secrets included. This is why the repository is private, and why the token
  that writes to it is scoped to this repository only.
- To migrate an agent that already runs elsewhere, push its data folder to the branch `<agent>/<instance>` before the
  first start: the restore does nothing when the branch does not exist, and leaves alone a folder that already holds files.

## `agents-fleet`: what runs where

One folder per **instance**: a machine and its Kubernetes. Each machine follows its own folder only, so two machines run
different agents without any pipeline telling them to.

```
.sops.yaml
instances/
  <instance>/
    kustomization.yaml    lists the files below
    sources.yaml          Git sources: the chart, and the agents repository
    agent-configs.yaml    one Flux Kustomization per agent: its ConfigMap, built from the agents repository
    defaults.yaml         what this instance does differently: timezone, model, storage class
    agents/<agent>.yaml   one HelmRelease per agent
    secrets/*.sops.yaml   Kubernetes Secrets, encrypted
```

### An agent

`agents/<agent>.yaml` is a Flux `HelmRelease` of the chart. What makes the agent is in its own `values`; what depends on
the instance comes from `defaults.yaml` through `valuesFrom`:

```yaml
apiVersion: helm.toolkit.fluxcd.io/v2
kind: HelmRelease
metadata:
  name: <agent>-<instance>
  namespace: <namespace>
spec:
  interval: 5m
  releaseName: <agent>-<instance>      # at most 53 characters, the limit of Helm
  chart:
    spec:
      chart: ./chart/agent-claude
      sourceRef: {kind: GitRepository, name: agent-claude-chart}
  valuesFrom:
    - {kind: ConfigMap, name: instance-defaults, valuesKey: values.yaml}
    - {kind: Secret, name: claude-tokens, valuesKey: values.yaml}
    - {kind: Secret, name: backup-token, valuesKey: values.yaml}
  values:
    enabled: true                       # one line to turn this agent off: false
    agent: <agent>
    config:
      existingConfigMap: <agent>-config
    backup:
      enabled: true
      remoteUrl: https://github.com/<owner>/agents-data.git
      remoteUser: x-access-token
```

To turn an agent off, set `enabled: false` in its own file: the pod and the Service are removed, and its data volume
stays. A `valuesFrom` entry whose Secret does not exist yet makes the release fail; add `optional: true` while you
prepare it.

### Agents that wake on a message

An agent that should only work when it is asked sets no schedule and no run at start, and adds the
[A2A bridge](https://github.com/Adsdworld/container-agent-to-agent), so that other agents and scripts, such as a CI job,
can send it a message:

```yaml
  values:
    interval: 0           # no scheduled run
    skipStartRun: true    # no run when the pod starts
    a2a:
      enabled: true
      oidc:               # or a static a2a.token
        issuer: https://<identity-provider>/application/o/<slug>/
        audience: <client-id>
        scope: a2a
```

Every message becomes a file in the inbox of the agent, which wakes it. An idle agent costs only its memory.

### Secrets

A secret is a Kubernetes Secret whose `values.yaml` holds chart values, for example the Claude tokens:

```yaml
apiVersion: v1
kind: Secret
metadata: {name: claude-tokens, namespace: <namespace>}
stringData:
  values.yaml: |
    claude:
      tokens: ["<token-1>", "<token-2>"]
```

Encrypt it with [SOPS](https://github.com/getsops/sops) and [age](https://github.com/FiloSottile/age) before it is
committed, so that only `data` and `stringData` are hidden and names stay readable in diffs. Each instance has its own
rule in `.sops.yaml`, with **two keys**: the key of the instance, which lives only in the cluster of that machine,
and an admin key that you keep in a password manager and use to edit or re-create secrets.

```yaml
creation_rules:
  - path_regex: instances[\\/]<instance>[\\/].*\.sops\.yaml$
    encrypted_regex: ^(data|stringData)$
    age: <public key of the instance>,<public key of the admin>
```

Another machine cannot read the secrets of this one. Never commit a secret before encrypting it, and never commit a key.

## Let a machine follow its folder

Install [Flux](https://fluxcd.io) (the source, kustomize and helm controllers are enough) and give it three things for
the fleet repository: a read-only deploy key, the age key of the instance to decrypt the secrets, and the path
`instances/<instance>`. A change merged on the default branch is then applied within minutes, and Flux fixes any drift.

**With pod-gitlab-ce.** The [pod-gitlab-ce](https://github.com/Adsdworld/pod-gitlab-ce) stack installs Flux in its k3s
and does this for each repository you list, in one variable of its `.env`:

```
FLUX_REPOS=ssh://git@github.com/<owner>/agents-fleet.git//instances/<instance>
```

Each repository listed becomes a *tenant*: it is applied in a namespace of its own, named after the owner and the
repository, with a restricted service account and admission policies, so a fleet cannot leave its namespace or touch
another one. The keys are placed once, outside the stack, in a folder per repository (`deploy-key` and `age.agekey`).
Someone else, a relative or a team, can have a fleet of their own on the same machine: they add their repository to the
list, and neither sees the secrets of the other. The stack is one way to get Flux; nothing in the fleet depends on it.

## Pitfalls

- **Names.** The chart names its objects `<agent>-<instance>`, cut to 52 characters: two agents whose names share their
  first 52 characters with the instance would collide. Keep names short and different early.
- **Secrets and `valuesFrom`.** A missing Secret fails the release unless the entry is `optional: true`.
- **A new chart value is not enough.** The chart that Flux follows is a Git branch: a value added to the chart does nothing
  until that branch is updated.
- **Several agents at once.** Starting many agents together makes them all call the model at the same time; use
  `skipStartRun` and stagger the schedules, or give them an inbox-only schedule.
- **Private repositories.** All three hold something sensitive, some of it unencrypted by design (the backups).

## Starting from this page with Claude Code

The repository has a skill, [`create-agent-fleet`](../.claude/skills/create-agent-fleet/SKILL.md), that walks Claude
Code through these steps for your own repositories.
