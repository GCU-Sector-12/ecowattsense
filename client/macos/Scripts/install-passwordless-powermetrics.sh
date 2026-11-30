#!/bin/bash
# Lets the app read CPU, GPU and Neural Engine power without asking for the
# administrator password every time. Run it ONCE, from a Terminal, as yourself:
#
#     sudo Scripts/install-passwordless-powermetrics.sh
#
# What it does: it adds one line to /etc/sudoers.d. The line lets your user run
# /usr/bin/powermetrics as root, without a password, with EXACTLY these arguments:
#
#     --samplers cpu_power,gpu_power,ane_power --format plist -i 1000
#
# What this means for security:
# - Only that one command, with those arguments. Any other powermetrics call (for
#   example one that writes a file with -o) still asks for the password.
# - powermetrics is in /usr/bin, which macOS protects, so nobody can swap it.
# - Any program that runs as YOUR user can start that command as root without a
#   password. It only reads power numbers (about 1 W resolution, no process names).
# - It changes a system setting. Remove it with Scripts/uninstall-passwordless-powermetrics.sh.
#
# The new file is checked with visudo before it is installed, because a broken
# sudoers file can lock you out of sudo.
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "Run this with sudo:  sudo $0" >&2
    exit 1
fi

user="${SUDO_USER:-}"
if [ -z "$user" ] || [ "$user" = "root" ]; then
    echo "Run it with sudo from your own account (not as root), so we know which user to allow." >&2
    exit 1
fi

target="/etc/sudoers.d/ecowattsense-powermetrics"
arguments='--samplers cpu_power\,gpu_power\,ane_power --format plist -i 1000'

if ! grep -qE '^[#@]includedir[[:space:]]+(/private)?/etc/sudoers\.d' /etc/sudoers; then
    echo "/etc/sudoers does not include /etc/sudoers.d on this Mac. Nothing was changed." >&2
    exit 1
fi

draft="$(mktemp)"
trap 'rm -f "$draft"' EXIT
cat > "$draft" <<RULE
# EcoWattSense: $user may run powermetrics as root without a password, with exactly these arguments.
# Added by Scripts/install-passwordless-powermetrics.sh. Remove with Scripts/uninstall-passwordless-powermetrics.sh.
$user ALL=(root) NOPASSWD: /usr/bin/powermetrics $arguments
RULE

echo "The new rule:"
sed 's/^/    /' "$draft"

visudo -cf "$draft" >/dev/null || { echo "The rule did not pass visudo. Nothing was changed." >&2; exit 1; }

install -m 0440 -o root -g wheel "$draft" "$target"
visudo -c >/dev/null || { rm -f "$target"; echo "The whole sudoers setup failed the check, so the rule was removed again." >&2; exit 1; }

echo
echo "Installed $target"
echo "Test it as yourself (it should print samples, not ask for a password):"
echo "    sudo -n /usr/bin/powermetrics --samplers cpu_power,gpu_power,ane_power --format plist -i 1000 -n 1 | head -c 200"
