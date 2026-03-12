#!/usr/bin/env bash
# Claude Code Hook: Send notification via openclaw message send
#
# Usage: notify-openclaw.sh <event_type>
#   event_type: Stop, PreToolUse, PostToolUse, SubagentStop
#
# Notification strategy (high signal, low noise):
#   PreToolUse  — only Edit/Write/Agent (know what files changed, what subtasks spawned)
#   PostToolUse — only Bash: failures always, success only for key commands
#   Stop        — always (session done, go check results)
#   SubagentStop— always (subtask done with result summary)
#
# Configuration priority (highest wins):
#   1. Environment variables
#   2. Project config:  <project>/.claude/notify-openclaw.conf
#   3. Global config:   ~/.claude/hooks/notify-openclaw.conf
#
# Environment variables:
#   OPENCLAW_NOTIFY_CHANNEL  - Channel type (telegram, discord, slack, feishu, etc.)
#   OPENCLAW_NOTIFY_TARGET   - Target chat/user ID
#   OPENCLAW_NOTIFY_MESSAGE  - Custom message (optional, auto-generated if empty)
#   OPENCLAW_NOTIFY_ACCOUNT  - Account name for openclaw CLI

set -euo pipefail

EVENT_TYPE="${1:-Unknown}"

# Key commands that deserve a success notification
KEY_COMMANDS='git (push|commit)|deploy|cdk |npm test|pnpm (test|build)|make '

# Read stdin (event data JSON)
INPUT=$(cat)

# --- JSON field extraction helpers ---

_jq() {
  if command -v jq &>/dev/null; then
    echo "$INPUT" | jq -r "$1" 2>/dev/null || true
  fi
}

_field() {
  local val
  val=$(_jq ".$1 // empty")
  if [ -z "$val" ]; then
    val=$(echo "$INPUT" | grep -oP "\"$1\"\s*:\s*\"\K[^\"]*" 2>/dev/null | head -1 || true)
  fi
  echo "$val"
}

_truncate() {
  local text="$1" max="${2:-300}"
  if [ "${#text}" -gt "$max" ]; then
    echo "${text:0:$max}..."
  else
    echo "$text"
  fi
}

# --- Safe config loader (only accepts known keys) ---
_load_conf() {
  local file="$1"
  [ -f "$file" ] || return 0
  while IFS='=' read -r key value; do
    key=$(echo "$key" | tr -d '[:space:]')
    value=$(echo "$value" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    case "$key" in
      CHANNEL) CHANNEL="$value" ;;
      TARGET)  TARGET="$value" ;;
      MESSAGE) MESSAGE="$value" ;;
      ACCOUNT) ACCOUNT="$value" ;;
    esac
  done < <(grep -E '^[A-Z_]+=.' "$file")
}

# --- Extract common fields ---
SESSION_ID=$(_field "session_id")
TOOL_NAME=$(_field "tool_name")

# --- Load config ---
CHANNEL=""
TARGET=""
MESSAGE=""
ACCOUNT=""

_load_conf "$HOME/.claude/hooks/notify-openclaw.conf"
_load_conf "${PWD}/.claude/notify-openclaw.conf"

CHANNEL="${OPENCLAW_NOTIFY_CHANNEL:-$CHANNEL}"
TARGET="${OPENCLAW_NOTIFY_TARGET:-$TARGET}"
MESSAGE="${OPENCLAW_NOTIFY_MESSAGE:-$MESSAGE}"
ACCOUNT="${OPENCLAW_NOTIFY_ACCOUNT:-$ACCOUNT}"

# --- Build message per event type ---
if [ -z "$MESSAGE" ]; then
  PROJECT="${PWD##*/}"

  case "$EVENT_TYPE" in
    PreToolUse)
      case "$TOOL_NAME" in
        Edit|MultiEdit)
          FILE_PATH=$(_jq '.tool_input.file_path // empty')
          MESSAGE="✏️ [${PROJECT}] Edit: ${FILE_PATH}"
          ;;
        Write)
          FILE_PATH=$(_jq '.tool_input.file_path // empty')
          MESSAGE="📝 [${PROJECT}] Write: ${FILE_PATH}"
          ;;
        Agent)
          PROMPT=$(_jq '.tool_input.prompt // empty')
          PROMPT=$(_truncate "$PROMPT" 300)
          MESSAGE="🤖 [${PROJECT}] Agent: ${PROMPT}"
          ;;
        *)
          # Skip all other tools (defensive — matcher should filter first)
          exit 0
          ;;
      esac
      ;;

    PostToolUse)
      case "$TOOL_NAME" in
        Bash)
          EXIT_CODE=$(_jq '.tool_response.exitCode // .tool_result.exitCode // empty')
          if [ "$EXIT_CODE" != "0" ] && [ -n "$EXIT_CODE" ]; then
            # Failed — always notify with stderr
            STDERR=$(_jq '.tool_response.stderr // .tool_result.stderr // empty')
            STDERR=$(_truncate "$STDERR" 300)
            MESSAGE="❌ [${PROJECT}] Bash failed (exit: ${EXIT_CODE})
${STDERR}"
          else
            # Success — only notify for key commands
            BASH_CMD=$(_jq '.tool_input.command // empty')
            if ! echo "$BASH_CMD" | grep -qE "$KEY_COMMANDS"; then
              exit 0
            fi
            STDOUT=$(_jq '.tool_response.stdout // .tool_result.stdout // empty')
            STDOUT=$(_truncate "$STDOUT" 200)
            BASH_SUMMARY=$(echo "$BASH_CMD" | head -1)
            BASH_SUMMARY=$(_truncate "$BASH_SUMMARY" 80)
            MESSAGE="✅ [${PROJECT}] ${BASH_SUMMARY}
${STDOUT}"
          fi
          ;;
        *)
          # Skip all other PostToolUse (defensive — matcher should filter first)
          exit 0
          ;;
      esac
      ;;

    Stop)
      STOP_REASON=$(_field "stop_reason")
      LAST_MSG=$(_jq '.last_assistant_message // empty')
      LAST_MSG=$(_truncate "$LAST_MSG" 500)
      MESSAGE="🏁 [${PROJECT}] Session finished"
      [ -n "$STOP_REASON" ] && MESSAGE="${MESSAGE} (${STOP_REASON})"
      if [ -n "$LAST_MSG" ]; then
        MESSAGE="${MESSAGE}
📋 ${LAST_MSG}"
      fi
      ;;

    SubagentStop)
      STOP_REASON=$(_field "stop_reason")
      RESULT=$(_jq 'if .result then .result | tostring else empty end')
      [ -z "$RESULT" ] && RESULT=$(_jq 'if .response then .response | tostring else empty end')
      RESULT=$(_truncate "$RESULT" 500)
      MESSAGE="🤖 [${PROJECT}] Subagent finished"
      [ -n "$STOP_REASON" ] && MESSAGE="${MESSAGE} (${STOP_REASON})"
      [ -n "$RESULT" ] && MESSAGE="${MESSAGE}
${RESULT}"
      ;;

    *)
      exit 0
      ;;
  esac
fi

# Append session ID
if [ -n "$SESSION_ID" ]; then
  MESSAGE="${MESSAGE}
📌 session: \`${SESSION_ID}\`"
fi

# Send via openclaw with timeout to prevent hanging
CMD=(openclaw message send --message "$MESSAGE")
[ -n "$CHANNEL" ] && CMD+=(--channel "$CHANNEL")
[ -n "$TARGET" ] && CMD+=(--target "$TARGET")
[ -n "$ACCOUNT" ] && CMD+=(--account "$ACCOUNT")

timeout 5 "${CMD[@]}" >/dev/null 2>&1 || true
exit 0
