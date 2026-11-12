#!/bin/bash
set -euo pipefail
test -f /opt/oracle/oradata/.brown-db-ready
sqlplus -s / as sysdba @/opt/oracle/scripts/startup/setup.init >/dev/null 2>&1
