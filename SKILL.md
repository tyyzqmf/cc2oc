---
name: cc2oc
description: |
  Bridge Claude Code hooks to OpenClaw messaging channels (Feishu, Slack, Telegram, Discord, etc.).
  Use when setting up Claude Code notification hooks, configuring hook-to-chat routing, or wrapping Claude Code
  invocations with notification context. Triggers on: "cc2oc", "notify", "hook notification", "Claude Code hooks",
  "send Claude Code progress to chat", "route notifications", "claude-with-context".
---

# cc2oc — Claude Code → OpenClaw

Route Claude Code hook events to OpenClaw messaging channels. Two components:

1. **notify-openclaw.sh** — Hook script that sends filtered notifications via `openclaw message send`
2. **claude-with-context.sh** — Wrapper that injects channel/target routing into Claude Code's environment

## Install

```bash
# Copy scripts to ~/.claude/hooks/
cp scripts/notify-openclaw.sh ~/.claude/hooks/notify-openclaw.sh
cp scripts/claude-with-context.sh ~/.claude/hooks/claude-with-context.sh
chmod +x ~/.claude/hooks/notify-openclaw.sh ~/.claude/hooks/claude-with-context.sh
```

## Configure Hooks

Add to `~/.claude/settings.json` (global) or `<project>/.claude/settings.json` (per-project):

```json
{
  "hooks": {
    "PreToolUse": [{
      "matcher": "Edit|MultiEdit|Write|Agent",
      "hooks": [{"type": "command", "command": "~/.claude/hooks/notify-openclaw.sh PreToolUse", "timeout": 15}]
    }],
    "PostToolUse": [{
      "matcher": "Bash",
      "hooks": [{"type": "command", "command": "~/.claude/hooks/notify-openclaw.sh PostToolUse", "timeout": 15}]
    }],
    "Stop": [{
      "hooks": [{"type": "command", "command": "~/.claude/hooks/notify-openclaw.sh Stop", "timeout": 15}]
    }],
    "SubagentStop": [{
      "hooks": [{"type": "command", "command": "~/.claude/hooks/notify-openclaw.sh SubagentStop", "timeout": 15}]
    }]
  }
}
```

## Set Default Target

Create `~/.claude/hooks/notify-openclaw.conf`:

```
CHANNEL=feishu
TARGET=chat:oc_your_group_id
ACCOUNT=default
```

Override per-project with `<project>/.claude/notify-openclaw.conf`.

## Route Notifications Dynamically

When an OpenClaw agent launches Claude Code, use the wrapper to route notifications back to the originating channel:

```bash
~/.claude/hooks/claude-with-context.sh \
  --channel feishu --target chat:oc_xxx --account dev -- \
  claude --session-id "issue-8-dev" --permission-mode bypassPermissions --print 'task'
```

Environment variables set by the wrapper (highest priority):
- `OPENCLAW_NOTIFY_CHANNEL` — channel type
- `OPENCLAW_NOTIFY_TARGET` — chat/user ID
- `OPENCLAW_NOTIFY_ACCOUNT` — openclaw account name

## What Gets Notified

| Event | Filter | Content |
|-------|--------|---------|
| PreToolUse | Edit/Write/Agent only | File path or agent prompt |
| PostToolUse | Bash only | Failures always; success only for key commands (git push/commit, deploy, cdk, npm test) |
| Stop | Always | `last_assistant_message` (task summary, truncated 500 chars) |
| SubagentStop | Always | Result summary |

All other tools (Read, Glob, Grep, MCP) are silently skipped.

## Config Priority

1. Environment variables (from wrapper or manual export)
2. Project config: `<project>/.claude/notify-openclaw.conf`
3. Global config: `~/.claude/hooks/notify-openclaw.conf`

## Customize Key Commands

Edit `KEY_COMMANDS` in `notify-openclaw.sh` to control which successful Bash commands trigger notifications:

```bash
KEY_COMMANDS='git (push|commit)|deploy|cdk |npm test|pnpm (test|build)|make '
```
