#!/bin/sh
set -eu
DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
if [ "$(id -u)" -eq 0 ]; then
    echo "Run as the normal AzerothCore user, not root." >&2
    exit 1
fi
if [ "$DIR" != "$HOME/wot-panel/web-panel" ]; then
    echo "Expected checkout at $HOME/wot-panel/web-panel." >&2
    exit 1
fi
if ! command -v systemctl >/dev/null || ! command -v loginctl >/dev/null; then
    echo "systemd and logind are required." >&2
    exit 1
fi
if [ "$(loginctl show-user "$(id -un)" -p Linger --value)" != "yes" ]; then
    sudo loginctl enable-linger "$(id -un)"
fi
mkdir -p "$HOME/.config/systemd/user"
install -m 0644 "$DIR/wot-panel.service" "$HOME/.config/systemd/user/wot-panel.service"
systemctl --user daemon-reload
systemctl --user enable wot-panel.service
systemctl --user restart wot-panel.service
sleep 2
systemctl --user status wot-panel.service --no-pager
