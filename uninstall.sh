#!/usr/bin/env bash
#
# Remove the RTL8188EUS (8188eu) driver and restore the stock in-kernel modules.
# Thin wrapper around 'install.sh --uninstall'.
#
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec "$here/install.sh" --uninstall
