#!/bin/bash
set -euo pipefail
test -f /etc/ords/config/.brown-ords-ready
cmp -s /tmp/brown-ords-boot-id /etc/ords/config/.brown-ords-ready
curl --fail --silent --show-error --max-time 4 \
  http://127.0.0.1:8080/ords/_/landing >/dev/null
