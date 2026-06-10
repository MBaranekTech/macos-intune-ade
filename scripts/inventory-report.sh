#!/bin/bash
#
# inventory-report.sh — Collect basic inventory and POST to a CMDB endpoint
# Frequency: Daily
# Run as: root
#
# Set CMDB_ENDPOINT and CMDB_TOKEN via your secrets pipeline before deploying.

set -euo pipefail

CMDB_ENDPOINT="${CMDB_ENDPOINT:-https://cmdb.contoso.com/api/v1/macos}"
CMDB_TOKEN="${CMDB_TOKEN:-REPLACE_ME}"

SERIAL=$(/usr/sbin/ioreg -l | awk '/IOPlatformSerialNumber/ { print $4; }' | tr -d '"')
HOSTNAME=$(/usr/sbin/scutil --get ComputerName)
MODEL=$(/usr/sbin/sysctl -n hw.model)
OS_VERSION=$(/usr/bin/sw_vers -productVersion)
OS_BUILD=$(/usr/bin/sw_vers -buildVersion)
CPU=$(/usr/sbin/sysctl -n machdep.cpu.brand_string)
RAM_GB=$(($(/usr/sbin/sysctl -n hw.memsize) / 1073741824))
DISK_FREE=$(/bin/df -h / | /usr/bin/awk 'NR==2 {print $4}')
FV_STATUS=$(/usr/bin/fdesetup status | /usr/bin/head -n1)
LAST_BOOT=$(/usr/bin/who -b | /usr/bin/awk '{print $3, $4}')

PAYLOAD=$(/bin/cat <<EOF
{
  "serial": "${SERIAL}",
  "hostname": "${HOSTNAME}",
  "model": "${MODEL}",
  "os_version": "${OS_VERSION}",
  "os_build": "${OS_BUILD}",
  "cpu": "${CPU}",
  "ram_gb": ${RAM_GB},
  "disk_free": "${DISK_FREE}",
  "filevault": "${FV_STATUS}",
  "last_boot": "${LAST_BOOT}",
  "reported_at": "$(/bin/date -u +%Y-%m-%dT%H:%M:%SZ)"
}
EOF
)

/usr/bin/curl -fsS -X POST "${CMDB_ENDPOINT}" \
    -H "Authorization: Bearer ${CMDB_TOKEN}" \
    -H "Content-Type: application/json" \
    -d "${PAYLOAD}"

echo "Inventory reported for ${SERIAL}"
