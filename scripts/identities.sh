#!/usr/bin/env bash
set -euo pipefail

# List (team, agent) pairs registered for a given (project_path, agent_type).
#
# Usage: identities.sh <project_path> <agent_type> [--self]
#
# --self: the caller is resolving its own session's identity. When AGMSG_AGENT
# is set, list that name's (team, agent) pairs for this type, whatever project
# it was joined from.
#
# Output: one "<team>\t<agent>" line per registered pair, tab-separated.
# Empty output (and exit 0) when no pair matches. Pairs are deduplicated.
#
# Used by:
#   - whoami.sh        — exact-match enumeration for identity resolution
#   - watch.sh         — subscription set for the monitor delivery mode
#   - check-inbox.sh   — turn-mode fallback enumeration

PROJECT_PATH="${1:?Usage: identities.sh <project_path> <agent_type>}"
AGENT_TYPE="${2:?Missing agent_type}"
AGENT_TYPE_SQL=$(printf '%s' "$AGENT_TYPE" | LC_ALL=C sed "s/'/''/g")
SELF_NAME=""
[ "${3:-}" != "--self" ] || SELF_NAME="${AGMSG_AGENT:-}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"  # resolve-project.sh requires SKILL_DIR
TEAMS_DIR="$SCRIPT_DIR/../teams"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/resolve-project.sh"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/storage.sh"
if [ -n "$SELF_NAME" ]; then
  MATCH_SQL="name = '$(printf '%s' "$SELF_NAME" | LC_ALL=C sed "s/'/''/g")'"
else
  MATCH_SQL="json_extract(r.value, '\$.project') IN ($(agmsg_project_sql_in_list "$PROJECT_PATH"))"
fi
FOUND=""

[ -d "$TEAMS_DIR" ] || exit 0

for config_file in "$TEAMS_DIR"/*/config.json; do
  [ -f "$config_file" ] || continue
  cfg_sql=$(agmsg_sql_readfile_path "$config_file")
  TEAM_NAME=$(agmsg_sqlite_mem "
    WITH raw(json) AS (SELECT CAST(readfile('$cfg_sql') AS TEXT)),
    cfg(json) AS (SELECT CASE WHEN json_valid(json) THEN json END FROM raw)
    SELECT json_extract(json, '\$.name') FROM cfg;
  ")
  [ -z "$TEAM_NAME" ] && continue
  [ "$TEAM_NAME" = "null" ] && continue
  TEAM_SQL=$(printf '%s' "$TEAM_NAME" | LC_ALL=C sed "s/'/''/g")

  rows=$(agmsg_sqlite_mem -separator $'\t' "
    WITH raw(json) AS (SELECT CAST(readfile('$cfg_sql') AS TEXT)),
    cfg(json) AS (SELECT CASE WHEN json_valid(json) THEN json END FROM raw),
    agents AS (
      SELECT
        key AS name,
        CASE
          WHEN json_type(json_extract(value, '\$.registrations')) = 'array' THEN json_extract(value, '\$.registrations')
          ELSE json_array(json_object('type', json_extract(value, '\$.type'), 'project', json_extract(value, '\$.project')))
        END AS registrations
      FROM cfg, json_each(json_extract(cfg.json, '\$.agents'))
    )
    SELECT DISTINCT '$TEAM_SQL' AS team, name
    FROM agents, json_each(agents.registrations) AS r
    WHERE $MATCH_SQL
      AND json_extract(r.value, '\$.type') = '$AGENT_TYPE_SQL'
    ORDER BY team, name;
  ")
  [ -n "$rows" ] || continue
  printf '%s\n' "$rows"
  FOUND=1
done

if [ -n "$SELF_NAME" ] && [ -z "$FOUND" ]; then
  echo "agmsg: AGMSG_AGENT=$SELF_NAME is not joined as $AGENT_TYPE in any team" >&2
fi
