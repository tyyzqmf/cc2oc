#!/usr/bin/env bash
# claude-with-context.sh — Wrapper that injects notification routing into Claude Code
#
# Automatically sets OPENCLAW_NOTIFY_CHANNEL and OPENCLAW_NOTIFY_TARGET
# so hooks (notify-openclaw.sh) know where to send notifications.
#
# Usage:
#   claude-with-context.sh --channel feishu --target oc_xxx [--account pm] -- claude [args...]
#   claude-with-context.sh --channel slack --target C0AJR2706D6 -- claude --session-id "issue-8" -p '...'
#
# If no --channel/--target provided, falls back to config file defaults.
# The '--' separator is required before the claude command.
#
# Examples:
#   # Dev agent in feishu collaboration group
#   claude-with-context.sh --channel feishu --target oc_e6a800ad3156bda061ed0d0a50b34c46 --account dev -- \
#     claude --session-id "issue-8-dev" --permission-mode bypassPermissions --print 'implement feature X'
#
#   # Trading agent in slack channel
#   claude-with-context.sh --channel slack --target C0AJR2706D6 -- \
#     claude --session-id "trading-task" --permission-mode bypassPermissions --print 'analyze portfolio'

set -euo pipefail

CHANNEL=""
TARGET=""
ACCOUNT=""

# Parse our arguments (before --)
while [[ $# -gt 0 ]]; do
  case "$1" in
    --channel)
      CHANNEL="$2"; shift 2 ;;
    --target)
      TARGET="$2"; shift 2 ;;
    --account)
      ACCOUNT="$2"; shift 2 ;;
    --)
      shift; break ;;
    *)
      echo "Error: Unknown option '$1'. Use -- before claude command." >&2
      echo "Usage: $0 --channel <ch> --target <id> [--account <id>] -- claude [args...]" >&2
      exit 1 ;;
  esac
done

if [[ $# -eq 0 ]]; then
  echo "Error: No command after --. Usage: $0 --channel feishu --target oc_xxx -- claude [args...]" >&2
  exit 1
fi

# Export notification routing
[[ -n "$CHANNEL" ]] && export OPENCLAW_NOTIFY_CHANNEL="$CHANNEL"
[[ -n "$TARGET" ]]  && export OPENCLAW_NOTIFY_TARGET="$TARGET"
[[ -n "$ACCOUNT" ]] && export OPENCLAW_NOTIFY_ACCOUNT="$ACCOUNT"

# Execute claude with all remaining args
exec "$@"
