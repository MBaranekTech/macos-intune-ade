#!/bin/bash
#
# install-rosetta.sh — Install Rosetta 2 silently on Apple Silicon Macs
# Frequency: Once at enrollment
# Run as: root

set -euo pipefail

ARCH=$(/usr/bin/arch)

if [[ "${ARCH}" != "arm64" ]]; then
    echo "Intel Mac detected — Rosetta not required. Exiting."
    exit 0
fi

if /usr/bin/pgrep -q oahd; then
    echo "Rosetta already installed."
    exit 0
fi

/usr/sbin/softwareupdate --install-rosetta --agree-to-license
echo "Rosetta installed."
