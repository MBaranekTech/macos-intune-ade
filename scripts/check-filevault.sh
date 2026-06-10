#!/bin/bash
#
# check-filevault.sh — Custom compliance: returns FileVault status as JSON
# Frequency: On compliance check
# Run as: root
# Used by: Intune custom compliance settings (advanced)

set -euo pipefail

STATUS=$(/usr/bin/fdesetup status)

if echo "${STATUS}" | /usr/bin/grep -q "FileVault is On"; then
    FV_ENABLED="true"
else
    FV_ENABLED="false"
fi

# Custom compliance script output must be a single JSON line
echo "{\"FileVaultEnabled\":\"${FV_ENABLED}\"}"
