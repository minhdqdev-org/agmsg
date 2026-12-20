#!/usr/bin/env bats

load test_helper

setup() {
  setup_test_env
  unset AGMSG_AGENT
  bash "$SCRIPTS/join.sh" alpha lead claude-code /tmp/proj-a >/dev/null
  bash "$SCRIPTS/join.sh" alpha other claude-code /tmp/proj-b >/dev/null
}

teardown() {
  teardown_test_env
}

@test "AGMSG_AGENT names the session from a folder it never joined" {
  AGMSG_AGENT=lead run bash "$SCRIPTS/whoami.sh" /tmp/elsewhere claude-code
  [ "$status" -eq 0 ]
  [[ "$output" == "agent=lead teams=alpha "* ]]
}

@test "AGMSG_AGENT wins over the folder's own registration" {
  AGMSG_AGENT=lead run bash "$SCRIPTS/whoami.sh" /tmp/proj-b claude-code
  [[ "$output" == "agent=lead teams=alpha "* ]]
}

@test "without AGMSG_AGENT the folder decides" {
  run bash "$SCRIPTS/whoami.sh" /tmp/proj-b claude-code
  [[ "$output" == "agent=other teams=alpha "* ]]
}

@test "AGMSG_AGENT that is not joined does not fall back to the folder's name" {
  AGMSG_AGENT=nobody run bash "$SCRIPTS/identities.sh" /tmp/proj-b claude-code --self
  [ "$status" -eq 0 ]
  [[ "$output" == *"AGMSG_AGENT=nobody is not joined"* ]]
  [[ "$output" != *"other"* ]]
}

@test "AGMSG_AGENT only matches the same agent type" {
  AGMSG_AGENT=lead run bash "$SCRIPTS/identities.sh" /tmp/proj-a codex --self
  [[ "$output" != *"alpha"* ]]
}

@test "AGMSG_AGENT does not change listings for another project" {
  AGMSG_AGENT=lead run bash "$SCRIPTS/identities.sh" /tmp/proj-b claude-code
  [ "$output" = "$(printf 'alpha\tother')" ]
}

@test "actas can still claim another name of the folder" {
  AGMSG_AGENT=lead run bash "$SCRIPTS/actas-claim.sh" /tmp/proj-b claude-code other sess-1
  [[ "$output" == "status=ok team=alpha"* ]]
}
