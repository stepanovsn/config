#!/bin/bash

# Docker build
docker build \
  --build-arg UID=$(id -u) \
  --build-arg GID=$(id -g) \
  -t agentic .

# Opencode config
mkdir -p "$HOME/.config/opencode/share"

# Kimi config
KIMI_HOME="$HOME/.kimi-code/"
mkdir -p "${KIMI_HOME}"
KIMI_MCP_FILE="${KIMI_HOME}/mcp.json"
if [ ! -f "${KIMI_MCP_FILE}" ]; then
    cp kimi/mcp.json "${KIMI_MCP_FILE}"
fi
