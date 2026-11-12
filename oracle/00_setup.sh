#!/bin/bash
set -euo pipefail
umask 077
source /opt/brown-scripts/common.sh
ROOT=/opt/oracle/oradata/FREE
MARKER=/opt/oracle/oradata/.brown-db-ready
LOG=/opt/oracle/oradata/.brown-db-setup.log
for name in ORACLE_PWD TDE_PASSWORD TLS_PASSWORD FUSABASE_DBA_PASSWORD DEMO_PASSWORD; do
  [[ "${!name}" =~ ^[A-Za-z0-9_]+$ ]] || { echo "Unsupported characters in $name; use letters, numbers and underscores."; exit 1; }
done
fail() { local rc=$?; trap - ERR; echo 'Brown database setup failed:'; tail -60 "$LOG" | redact; exit "$rc"; }
trap fail ERR
run_sql() {
  local tmp rc=0
  tmp=$(mktemp)
  { printf 'WHENEVER SQLERROR EXIT SQL.SQLCODE\nSET ECHO OFF VERIFY OFF\n'; cat; printf '\nEXIT SUCCESS\n'; } | sqlplus -s / as sysdba >"$tmp" 2>&1 || rc=$?
  cat "$tmp" >>"$LOG"
  if grep -Eq '(ORA-|SP2-|PLS-)[0-9]+' "$tmp"; then rc=1; fi
  rm -f "$tmp"
  return "$rc"
}
scalar() {
  sqlplus -s / as sysdba <<SQL | sed '/^[[:space:]]*$/d' | tr -d '\r' | tail -1 | xargs
WHENEVER SQLERROR EXIT SQL.SQLCODE
SET PAGES 0 FEEDBACK OFF HEADING OFF VERIFY OFF ECHO OFF
$1
EXIT SUCCESS
SQL
}
if [[ -f "$MARKER" ]]; then
  bash /opt/brown-scripts/db-health.sh
  echo 'Brown database persistent setup verified.'
  exit 0
fi
mkdir -p "$ROOT/tde"
chmod 700 "$ROOT/tde"
compat=$(scalar "SELECT value FROM v\$parameter WHERE name='compatible';")
wallet_root=$(scalar "SELECT NVL(value,'UNSET') FROM v\$parameter WHERE name='wallet_root';")
IFS=. read -r major minor rest <<<"$compat"
changes=''
if (( major<23 || (major==23 && minor<9) )); then
  changes+="ALTER SYSTEM SET compatible='23.9.0' SCOPE=SPFILE;"$'\n'
fi
if [[ "$wallet_root" == UNSET ]]; then
  changes+="ALTER SYSTEM SET wallet_root='$ROOT' SCOPE=SPFILE;"$'\n'
elif [[ "$wallet_root" != "$ROOT" ]]; then
  echo 'Unexpected WALLET_ROOT; refusing to replace an existing wallet configuration.'; exit 1
fi
if [[ -n "$changes" ]]; then
  run_sql <<SQL
$changes
SHUTDOWN IMMEDIATE;
STARTUP;
SQL
fi
strings=$(scalar "ALTER SESSION SET CONTAINER=FREEPDB1;
SELECT value FROM v\$parameter WHERE name='max_string_size';")
if [[ "$strings" == STANDARD ]]; then
  run_sql <<'SQL'
ALTER PLUGGABLE DATABASE FREEPDB1 CLOSE;
ALTER PLUGGABLE DATABASE FREEPDB1 OPEN UPGRADE;
ALTER SESSION SET CONTAINER=FREEPDB1;
ALTER SYSTEM SET max_string_size=EXTENDED;
@?/rdbms/admin/utl32k.sql
ALTER SESSION SET CONTAINER=CDB$ROOT;
ALTER PLUGGABLE DATABASE FREEPDB1 CLOSE;
ALTER PLUGGABLE DATABASE FREEPDB1 OPEN;
ALTER SESSION SET CONTAINER=FREEPDB1;
@?/rdbms/admin/utlrp.sql
SQL
fi
run_sql <<'SQL'
ALTER SYSTEM SET tde_configuration='KEYSTORE_CONFIGURATION=FILE' SCOPE=BOTH;
SQL
if [[ ! -f "$ROOT/tde/ewallet.p12" ]]; then
  run_sql <<SQL
ADMINISTER KEY MANAGEMENT CREATE KEYSTORE IDENTIFIED BY "$TDE_PASSWORD";
SQL
fi
wallet=$(scalar 'SELECT status FROM v$encryption_wallet WHERE con_id=1;')
if [[ "$wallet" == CLOSED || "$wallet" == NOT_AVAILABLE ]]; then
  run_sql <<SQL
ADMINISTER KEY MANAGEMENT SET KEYSTORE OPEN IDENTIFIED BY "$TDE_PASSWORD" CONTAINER=ALL;
SQL
fi
key=$(scalar "ALTER SESSION SET CONTAINER=FREEPDB1;
SELECT masterkey_activated FROM v\$database_key_info;")
if [[ "$key" != YES ]]; then
  run_sql <<SQL
ADMINISTER KEY MANAGEMENT SET KEY IDENTIFIED BY "$TDE_PASSWORD" WITH BACKUP CONTAINER=ALL;
SQL
fi
if [[ ! -f "$ROOT/tde/cwallet.sso" ]]; then
  run_sql <<SQL
ADMINISTER KEY MANAGEMENT CREATE AUTO_LOGIN KEYSTORE FROM KEYSTORE '$ROOT/tde' IDENTIFIED BY "$TDE_PASSWORD";
SQL
fi
run_sql <<SQL
ALTER SESSION SET CONTAINER=FREEPDB1;
DECLARE n NUMBER;
BEGIN
  SELECT COUNT(*) INTO n FROM dba_users WHERE username='FUSABASE_DBA';
  IF n=0 THEN EXECUTE IMMEDIATE 'CREATE USER FUSABASE_DBA IDENTIFIED BY "$FUSABASE_DBA_PASSWORD"'; END IF;
  SELECT COUNT(*) INTO n FROM dba_users WHERE username='TESTUSER';
  IF n=0 THEN EXECUTE IMMEDIATE 'CREATE USER TESTUSER IDENTIFIED BY "$DEMO_PASSWORD" DEFAULT TABLESPACE USERS QUOTA UNLIMITED ON USERS'; END IF;
END;
/
GRANT CREATE SESSION,DBA TO FUSABASE_DBA;
-- Preserve the original local demo/DBFS owner privileges (not app identity).
GRANT CONNECT,RESOURCE,DBFS_ROLE TO TESTUSER;
GRANT CREATE SESSION,CREATE TABLE,CREATE VIEW,CREATE PROCEDURE,CREATE ANY DIRECTORY TO TESTUSER;
SQL
GUID=$(scalar "SELECT RAWTOHEX(guid) FROM v\$pdbs WHERE name='FREEPDB1';")
TLS="$ROOT/$GUID/tls"
CA=/opt/oracle/oradata/brown-test-ca
CLIENT=/opt/oracle/tls-client
mkdir -p "$TLS" "$CA" "$CLIENT"
chmod 700 "$TLS" "$CA" "$CLIENT"
pki() { JAVA_TOOL_OPTIONS=-Xmx256m orapki "$@" >>"$LOG" 2>&1; }
if [[ ! -f /opt/oracle/oradata/.brown-tls-ready ]]; then
  # Build a complete certificate generation before exposing any wallet files.
  # On failure, the next attempt starts with a new private staging directory.
  BUILD=$(mktemp -d /opt/oracle/oradata/.brown-tls-build.XXXXXX)
  cleanup_tls_build() { [[ "$BUILD" == /opt/oracle/oradata/.brown-tls-build.* ]] && rm -rf "$BUILD"; }
  trap cleanup_tls_build EXIT
  mkdir -p "$BUILD/ca" "$BUILD/server" "$BUILD/client"
  pki wallet create -wallet "$BUILD/ca" -pwd "$TLS_PASSWORD" -auto_login
  pki wallet add -wallet "$BUILD/ca" -dn 'CN=Brown Local Test CA,O=Fusabase Local' -keysize 2048 -sign_alg sha256 -self_signed -validity 365 -pwd "$TLS_PASSWORD"
  pki wallet export -wallet "$BUILD/ca" -dn 'CN=Brown Local Test CA,O=Fusabase Local' -cert "$BUILD/ca/root.crt" -pwd "$TLS_PASSWORD"
  pki wallet create -wallet "$BUILD/server" -pwd "$TLS_PASSWORD" -auto_login
  pki wallet add -wallet "$BUILD/server" -trusted_cert -cert "$BUILD/ca/root.crt" -pwd "$TLS_PASSWORD"
  pki wallet add -wallet "$BUILD/server" -keysize 2048 -dn 'CN=brown-db,O=Fusabase Local' -pwd "$TLS_PASSWORD"
  pki wallet export -wallet "$BUILD/server" -dn 'CN=brown-db,O=Fusabase Local' -request "$BUILD/server/server.csr" -pwd "$TLS_PASSWORD"
  pki cert create -wallet "$BUILD/ca" -request "$BUILD/server/server.csr" -cert "$BUILD/server/server.crt" -validity 365 -sign_alg sha256 -pwd "$TLS_PASSWORD"
  pki wallet add -wallet "$BUILD/server" -user_cert -cert "$BUILD/server/server.crt" -pwd "$TLS_PASSWORD"
  pki wallet create -wallet "$BUILD/client" -pwd "$TLS_PASSWORD" -auto_login
  pki wallet add -wallet "$BUILD/client" -trusted_cert -cert "$BUILD/ca/root.crt" -pwd "$TLS_PASSWORD"
  for pair in "ca:$CA" "server:$TLS" "client:$CLIENT"; do
    source_dir=${pair%%:*}; target_dir=${pair#*:}
    for wallet_file in ewallet.p12 cwallet.sso; do
      cp "$BUILD/$source_dir/$wallet_file" "$target_dir/.$wallet_file.new"
      chmod 600 "$target_dir/.$wallet_file.new"
      mv -f "$target_dir/.$wallet_file.new" "$target_dir/$wallet_file"
    done
  done
  cp "$BUILD/ca/root.crt" "$CA/root.crt"
  cp "$BUILD/server/server.crt" "$TLS/server.crt"
  cleanup_tls_build
  trap - EXIT
  export BROWN_TLS_PATH="$TLS"
  "${PYTHON3_FILE:-/usr/libexec/platform-python3.6}" /opt/brown-scripts/configure-listener.py
  lsnrctl stop >>"$LOG" 2>&1
  lsnrctl start >>"$LOG" 2>&1
  run_sql <<'SQL'
ALTER SYSTEM REGISTER;
SQL
  touch /opt/oracle/oradata/.brown-tls-ready
fi
sqlplus -s / as sysdba @/opt/oracle/scripts/startup/setup.init >>"$LOG" 2>&1
# Only a successfully verified database may satisfy the Compose dependency.
touch "$MARKER"
echo 'Brown database setup complete: EXTENDED, TDE key, auto-login and TCPS listener.'
