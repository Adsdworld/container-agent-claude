FROM debian:trixie-slim

ARG CLAUDE_VERSION=stable
ARG SUPERCRONIC_VERSION=v0.2.52
ARG SUPERCRONIC_SHA256=e618162b8c48b42027460defcfebf68349011c99c65e263a9965623a035be48f

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
        ca-certificates curl wget jq git glab unzip sqlite3 \
        tini tzdata procps util-linux less nano \
        python3 python3-pip python3-venv python3-requests python3-yaml \
 && rm -rf /var/lib/apt/lists/*

# Cron without root: supercronic
RUN curl -fsSL -o /usr/local/bin/supercronic \
        "https://github.com/aptible/supercronic/releases/download/${SUPERCRONIC_VERSION}/supercronic-linux-amd64" \
 && echo "${SUPERCRONIC_SHA256}  /usr/local/bin/supercronic" | sha256sum -c - \
 && chmod 755 /usr/local/bin/supercronic

# Claude Code is installed by root, in a folder the agent can read but not change.
RUN mkdir /opt/claude \
 && HOME=/opt/claude bash -c 'curl -fsSL https://claude.ai/install.sh | bash -s "${CLAUDE_VERSION}"' \
 && ln -s /opt/claude/.local/bin/claude /usr/local/bin/claude \
 && chmod -R a+rX /opt/claude

# The agent: it owns /agent/data and nothing else.
RUN useradd --uid 1000 --user-group --no-create-home --home-dir /agent/data/home --shell /bin/bash agent

ENV HOME=/agent/data/home \
    PATH=/agent/data/venv/bin:/usr/local/bin:/usr/bin:/bin \
    CLAUDE_CONFIG_DIR=/agent/data/claude \
    DISABLE_AUTOUPDATER=1 \
    CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 \
    AGENT_MODEL=sonnet \
    AGENT_EFFORT=medium

COPY rootfs/ /
RUN chmod 755 /usr/local/bin/entrypoint.sh /usr/local/bin/agent-run /usr/local/bin/agent-exec /usr/local/bin/agent-scheduler /usr/local/bin/agent-ask \
 && git config --system --add safe.directory '*' \
 && mkdir -p /agent/config /agent/data \
 && chown agent:agent /agent/data

ARG IMAGE_VERSION=unknown
ENV AGENT_IMAGE_VERSION=$IMAGE_VERSION

USER 1000:1000
VOLUME ["/agent/config", "/agent/data"]
WORKDIR /agent/data
ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/entrypoint.sh"]
