---
name: create-agent-fleet
description: Create the three repositories of a fleet of container-agent-claude agents on Kubernetes (agents, agents-data, agents-fleet), or add an agent or an instance to an existing fleet. Use when the user wants to deploy several agents, keep them in Git with Flux, migrate an agent from Docker to Kubernetes, or turn one on or off.
---

# Create or extend an agent fleet

Read [docs/fleet.md](../../../docs/fleet.md) first: it defines the three repositories and the files of each. This skill
is the order of work. It is one method among others; if the user already has another way to deploy, follow theirs.

## Before you start

Ask, and do not guess:

- the **owner** (GitHub user or organisation) of the three repositories, and whether they exist yet (create them
  **private**);
- the **name of the instance** (a machine and its k3s) and how Flux is installed on it;
- which **agents** run on that instance, and which of them need a browser;
- whether an agent already runs elsewhere (its data must then be copied to `agents-data`, see below).

## Steps

1. **`agents`**: one directory per agent with `bible.md`, `mcp.json` (variables only), `environment.example` and a
   `kustomization.yaml` that generates `<agent>-config`. Never put a real `environment` file in it.
2. **`agents-fleet`**: `instances/<instance>/` with `sources.yaml`, `agent-configs.yaml`, `defaults.yaml`, one
   `agents/<agent>.yaml` per agent, and a `kustomization.yaml` that lists them. Put each agent's own settings
   (`enabled`, `interval`, `skipStartRun`, `a2a`, `storage`) in its own file, and only what depends on the machine in
   `defaults.yaml`. Start every new agent with `enabled: false`.
3. **Secrets**: create two age keys for the instance (one for the cluster, one kept by the owner), write the rules of
   `.sops.yaml`, then encrypt every `*.sops.yaml`. Never commit a secret or a key before it is encrypted; never print
   one in the conversation.
4. **`agents-data`**: nothing to write for a new agent. To migrate an existing one, push its data folder (and its browser
   profile) to the branch `<agent>/<instance>` *before* its first start, from a bare clone or a clone that keeps
   symbolic links.
5. **Check** before pushing: render each agent with `helm template` and the values of its file, check that every name is
   at most 52 characters once joined with the instance, that every `valuesFrom` Secret exists or is `optional: true`,
   and that no file holds a token (`grep` for `sk-ant`, `ghp_`, `github_pat_`, private key headers).
6. **Push** only after the user agrees, then turn agents on one at a time (`enabled: true`) and watch the pod.

## Rules

- Everything that creates a credential, a deploy key, a repository or a token, or that edits the configuration of the
  machine that runs Flux, needs the user's explicit yes.
- Keep the three repositories private.
- Do not copy secrets from one fleet to another: each fleet has its own keys.
