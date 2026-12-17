# Contributing

Thank you for helping. This page tells you how to get the software, how to give
feedback and how to propose a change.

## Get it

The image is `ghcr.io/adsdworld/container-agent-claude`, and the source is this
repository. The [README](README.md) starts an agent in four steps.

## Give feedback

- **A bug:** open an [issue](https://github.com/Adsdworld/container-agent-claude/issues/new/choose)
  with the bug report form. Give the commit of the image (first line of
  `agent.log`), what you did, what you expected and what happened. Reports and
  answers stay public in the issues.
- **An idea or a question:** open an issue too. Existing ideas are listed there.
- **A vulnerability:** do not open an issue, see [SECURITY.md](SECURITY.md).

You can write in English or in French; the documentation and the code are in English.

## Propose a change

1. Fork the repository and make a branch from `main`.
2. Make the change, small and with a clear purpose.
3. Open a pull request that says what changes and why. A maintainer reviews it,
   and it is merged when the checks pass.

### What a change must have

- **Scripts** (`rootfs/usr/local/bin/*`, `tests/*.sh`) pass `bash -n` and
  [ShellCheck](https://www.shellcheck.net) without warning. The `Dockerfile`
  passes [hadolint](https://github.com/hadolint/hadolint).
- **A test for any new behaviour.** A new variable, a new log line or a new rule
  comes with a scenario in `tests/smoke.sh`, or in `tests/token-order.sh` for the
  choice of a token. A fixed bug comes with a test that fails without the fix.
- **Documentation:** the README or [docs/reference.md](docs/reference.md) says
  what changed, in the same pull request.
- **Plain, simple code.** Prefer removing a feature to keeping a compatibility
  layer nobody asked for.

### Build and test

```bash
docker build -t agent:test .
tests/smoke.sh agent:test           # starts containers, needs sudo for one case
tests/token-order.sh agent:test     # the order in which tokens are used
shellcheck --exclude=SC1091 rootfs/usr/local/bin/* tests/*.sh
```

The same checks run on every pull request, and the image is published only when
they pass.
