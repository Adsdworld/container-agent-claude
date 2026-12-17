# Security policy

## Reporting a vulnerability

Please do not open a public issue for a vulnerability.

Report it privately with GitHub: open the
[Security tab](https://github.com/Adsdworld/container-agent-claude/security) of
this repository and choose **Report a vulnerability**. Say what you found, how to
reproduce it and which version of the image you used (the first line of
`agent.log` gives its commit).

You get an answer within 14 days. A vulnerability of medium severity or higher
(CVSS 4.0 or more) is fixed within 60 days, and the fix is published in a release
whose notes name it. You are credited unless you prefer not to be.

## What is covered

- the image and its scripts (`rootfs/`, `Dockerfile`);
- the Helm chart (`chart/agent-claude`);
- the workflows that build and publish the image.

## What is not a vulnerability

The agent runs Claude Code with `--dangerously-skip-permissions`: inside the
container it does what its bible and its judgment allow, and it can use
everything you give it (network, mounted files, tokens, MCP servers). That is by
design, and [the reference](docs/reference.md#security) says how to limit it.
Report it if the container lets the agent do more than that, for example write
outside `/agent/data`, gain root, or change its own read-only rules.

## Supported versions

The latest release, and the image built from `main`.
