#!/bin/bash
set -euo pipefail
umask 077
source /opt/brown-scripts/common.sh
CONFIG=/etc/ords/config
LOGDIR="$CONFIG/logs"
READY="$CONFIG/.brown-ords-ready"
INITIALIZED="$CONFIG/.brown-initialized"
FINGERPRINT_FILE="$CONFIG/.brown-iam-fingerprint"
BOOT_ID=$(cat /proc/sys/kernel/random/uuid)
printf '%s\n' "$BOOT_ID" >/tmp/brown-ords-boot-id
# Migrate the first verified local bootstrap marker, but never reuse readiness.
if [[ -f "$READY" && ! -f "$INITIALIZED" ]]; then mv "$READY" "$INITIALIZED"; fi
rm -f "$READY"
mkdir -p "$LOGDIR"
chmod 700 "$LOGDIR"
LOG="$LOGDIR/brown-bootstrap.log"
fail() { local rc=$?; trap - ERR; echo 'Brown ORDS bootstrap failed:'; tail -70 "$LOG" | redact; exit "$rc"; }
trap fail ERR
run() { "$@" 2>&1 | redact >>"$LOG"; }
db_sql() {
  local user=$1 password=$2
  { printf 'WHENEVER SQLERROR EXIT SQL.SQLCODE\nSET ECHO OFF VERIFY OFF\n';
    printf 'CONNECT %s/"%s"@//brown-db:1521/FREEPDB1\n' "$user" "$password";
    cat; printf '\nEXIT SUCCESS\n';
  } | run env JAVA_TOOL_OPTIONS=-Xmx256m /usr/bin/sql -s /nolog
}
# The official entrypoint installs base ORDS before this hook. Do not replace it.
if [[ ! -f "$INITIALIZED" ]]; then
  printf '%s\n' "$ORACLE_PWD" | run ords --config "$CONFIG" fusabase install \
    --admin-user SYS --feature-fusabase true --password-stdin --log-folder "$LOGDIR"
fi
# Reapply on EVERY creation/start: the official base entrypoint may update a pool.
JDBC_URL='jdbc:oracle:thin:@(DESCRIPTION=(ADDRESS=(PROTOCOL=TCPS)(HOST=brown-db)(PORT=2484))(CONNECT_DATA=(SERVICE_NAME=FREEPDB1))(SECURITY=(SSL_SERVER_DN_MATCH=YES)(SSL_SERVER_CERT_DN="CN=brown-db,O=Fusabase Local")(WALLET_LOCATION=/opt/oracle/tls-client)))'
run ords --config "$CONFIG" config set db.connectionType customurl
run ords --config "$CONFIG" config set db.customURL "$JDBC_URL"
run ords --config "$CONFIG" config set feature.fusabase true
run ords --config "$CONFIG" config verify
DESIRED_FINGERPRINT=$(printf '%s\0' "$IAM_DOMAIN_URL" "$IAM_ORDS_CLIENT_ID" "$IAM_ORDS_CLIENT_SECRET" "$IAM_DATABASE_APP_ID" "$IAM_DATABASE_SCOPE" | sha256sum | cut -d' ' -f1)
STORED_FINGERPRINT=$(cat "$FINGERPRINT_FILE" 2>/dev/null || true)
if [[ ! -f "$INITIALIZED" || "$DESIRED_FINGERPRINT" != "$STORED_FINGERPRINT" ]]; then
  printf '%s\n' '1' 'FUSABASE_DBA' "$FUSABASE_DBA_PASSWORD" "$IAM_DOMAIN_URL" \
    "$IAM_ORDS_CLIENT_ID" "$IAM_ORDS_CLIENT_SECRET" "$IAM_DATABASE_APP_ID" \
    "$IAM_DATABASE_SCOPE" | run ords --config "$CONFIG" fusabase enable-dds --log-folder "$LOGDIR"
fi
if [[ ! -f "$INITIALIZED" ]]; then
  db_sql FUSABASE_DBA "$FUSABASE_DBA_PASSWORD" <<'SQL'
BEGIN
  OBAAS_ADMIN.OBAAS_ENABLE_SCHEMA('TESTUSER','BASE_PATH','testuser',FALSE);
END;
/
COMMIT;
SQL
fi
db_sql FUSABASE_DBA "$FUSABASE_DBA_PASSWORD" <<SQL
DECLARE n NUMBER;
BEGIN
 SELECT COUNT(*) INTO n FROM v\$parameter WHERE name='identity_provider_type' AND value='OCI_IAM';
 IF n<>1 THEN RAISE_APPLICATION_ERROR(-20010,'IAM provider configuration missing'); END IF;
 SELECT COUNT(*) INTO n FROM dba_application_identities WHERE application_name='BAAS_EUSC_APP' AND lower(mapped_to)=lower('iam_oauth_client_id=$IAM_ORDS_CLIENT_ID');
 IF n<>1 THEN RAISE_APPLICATION_ERROR(-20011,'Application identity missing'); END IF;
 SELECT COUNT(*) INTO n FROM dba_role_privs WHERE grantee='TESTUSER' AND granted_role='BAAS_ROLE';
 IF n<>1 THEN RAISE_APPLICATION_ERROR(-20012,'TESTUSER enablement missing'); END IF;
END;
/
SQL
printf '%s\n' "$DESIRED_FINGERPRINT" >"$FINGERPRINT_FILE"
touch "$INITIALIZED"
printf '%s\n' "$BOOT_ID" >"$READY"
echo 'Brown ORDS bootstrap verified: TCPS/full DN, IAM DDS and TESTUSER enabled.'
