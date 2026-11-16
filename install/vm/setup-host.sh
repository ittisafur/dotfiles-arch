#!/bin/sh
# Tier 3 host setup: thin wrapper over install/94-virt.sh (only needs the sudo password).
# Not run by the agent. Usage: install/vm/setup-host.sh
set -eu
HERE=$(CDPATH= cd -P -- "$(dirname "$0")" && pwd)
INSTALL_DIR=$(CDPATH= cd -P -- "$HERE/.." && pwd)
DOTFILES_ROOT=$(CDPATH= cd -P -- "$INSTALL_DIR/.." && pwd)
export DOTFILES_ROOT INSTALL_DIR
. "$INSTALL_DIR/lib.sh"
. "$INSTALL_DIR/94-virt.sh"
sudo_keepalive
trap sudo_keepalive_stop EXIT
install_virt
ISO=${OMARCHY_ISO:-$HOME/Downloads/omarchy.iso}
[ -f "$ISO" ] || log "Omarchy ISO not found: download it from https://omarchy.org to $ISO (or set OMARCHY_ISO)"
log "next: install/vm/create-golden.sh"
