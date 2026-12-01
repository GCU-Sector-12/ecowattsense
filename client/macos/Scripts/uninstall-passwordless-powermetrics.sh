#!/bin/bash
# Removes the rule that Scripts/install-passwordless-powermetrics.sh added.
#
#     sudo Scripts/uninstall-passwordless-powermetrics.sh
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "Run this with sudo:  sudo $0" >&2
    exit 1
fi

target="/etc/sudoers.d/ecowattsense-powermetrics"
if [ ! -e "$target" ]; then
    echo "Nothing to remove: $target does not exist."
    exit 0
fi
rm -f "$target"
visudo -c >/dev/null
echo "Removed $target. powermetrics asks for the password again."
