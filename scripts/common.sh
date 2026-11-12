#!/bin/bash
# Never enable shell tracing: commands consume credentials from the environment.
redact() {
  local line value
  while IFS= read -r line || [[ -n "$line" ]]; do
    for value in "${ORACLE_PWD:-}" "${DEMO_PASSWORD:-}" "${ORACLE_USER_PWD:-}" "${ORDS_RUNTIME_PASSWORD:-}" "${TDE_PASSWORD:-}" "${TLS_PASSWORD:-}" \
      "${FUSABASE_DBA_PASSWORD:-}" "${IAM_ORDS_CLIENT_SECRET:-}" \
      "${IAM_ORDS_CLIENT_ID:-}" "${IAM_DATABASE_APP_ID:-}"; do
      [[ -z "$value" ]] || line=${line//"$value"/<redacted>}
    done
    printf '%s\n' "$line"
  done
}
