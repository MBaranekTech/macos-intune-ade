#!/bin/bash
#
# set-hostname.sh — Set Mac hostname/ComputerName/LocalHostName to MAC-<serial>
# Frequency: Once at enrollment
# Run as: root (default)

set -euo pipefail

SERIAL=$(/usr/sbin/ioreg -l | awk '/IOPlatformSerialNumber/ { print $4; }' | tr -d '"')
NEW_NAME="MAC-${SERIAL}"

/usr/sbin/scutil --set ComputerName "${NEW_NAME}"
/usr/sbin/scutil --set HostName "${NEW_NAME}"
/usr/sbin/scutil --set LocalHostName "${NEW_NAME}"
/usr/sbin/dscacheutil -flushcache

echo "Hostname set to ${NEW_NAME}"
