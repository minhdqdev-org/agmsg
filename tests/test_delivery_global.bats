#!/usr/bin/env bats

load test_helper

setup() {
  setup_test_env
  export AGMSG_AGENT_PID=""
  export SKILL_DIR="$TEST_SKILL_DIR"
  export CLAUDE_CONFIG_DIR="$(mktemp -d)"
  export SETTINGS="$CLAUDE_CONFIG_DIR/settings.json"
}

teardown() {
  teardown_test_env
  rm -rf "$CLAUDE_CONFIG_DIR"
}

events() { jq -r '.hooks | keys | join(",")' "$SETTINGS"; }

@test "global on writes the three hooks and keeps the user's own settings" {
  printf '{"model":"opus","hooks":{"SessionStart":[{"matcher":"","hooks":[{"type":"command","command":"echo mine"}]}]}}' > "$SETTINGS"
  run bash "$SCRIPTS/delivery.sh" global on
  [ "$status" -eq 0 ]
  [ "$(jq -r .model "$SETTINGS")" = opus ]
  [ "$(events)" = "SessionEnd,SessionStart,UserPromptSubmit" ]
  [ "$(jq '.hooks.SessionStart | length' "$SETTINGS")" -eq 2 ]
  jq -r '.hooks.SessionStart[].hooks[].command' "$SETTINGS" | grep -qx 'echo mine'
  jq -r '.hooks.SessionStart[].hooks[].command' "$SETTINGS" | grep -F 'AGMSG_GLOBAL_HOOK=1' | grep -qF '"${CLAUDE_PROJECT_DIR:-$PWD}"'
}

@test "global on twice changes nothing, and status says on" {
  bash "$SCRIPTS/delivery.sh" global on >/dev/null
  before="$(cat "$SETTINGS")"
  bash "$SCRIPTS/delivery.sh" global on >/dev/null
  [ "$(cat "$SETTINGS")" = "$before" ]
  run bash "$SCRIPTS/delivery.sh" global status
  [[ "$output" == "global: on"* ]]
}

@test "global off removes only agmsg's hooks" {
  printf '{"hooks":{"SessionStart":[{"matcher":"","hooks":[{"type":"command","command":"echo mine"}]}]}}' > "$SETTINGS"
  bash "$SCRIPTS/delivery.sh" global on >/dev/null
  run bash "$SCRIPTS/delivery.sh" global off
  [ "$status" -eq 0 ]
  [ "$(events)" = "SessionStart" ]
  [ "$(jq '.hooks.SessionStart | length' "$SETTINGS")" -eq 1 ]
  run bash "$SCRIPTS/delivery.sh" global status
  [ "$output" = "global: off" ]
}

@test "global off on a fresh machine leaves no settings behind" {
  run bash "$SCRIPTS/delivery.sh" global off
  [ "$status" -eq 0 ]
  [ "$(cat "$SETTINGS")" = "{}" ] || [ ! -s "$SETTINGS" ]
}

@test "a machine-wide hook steps aside for a folder with its own agmsg hooks" {
  proj="$(mktemp -d)"
  mkdir -p "$proj/.claude"
  printf '{"hooks":{"SessionStart":[{"matcher":"","hooks":[{"type":"command","command":"%s/scripts/session-start.sh claude-code x"}]}]}}' "$SKILL_DIR" > "$proj/.claude/settings.local.json"
  bash "$SCRIPTS/join.sh" team alice claude-code "$proj" >/dev/null
  run env AGMSG_GLOBAL_HOOK=1 AGMSG_RESOLVE_PROJECT=0 bash "$SCRIPTS/session-start.sh" claude-code "$proj" <<< '{"session_id":"s1"}'
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run env AGMSG_RESOLVE_PROJECT=0 bash "$SCRIPTS/session-start.sh" claude-code "$proj" <<< '{"session_id":"s1"}'
  [ -n "$output" ]
  rm -rf "$proj"
}
