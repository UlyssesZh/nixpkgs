#!/usr/bin/env bash
set -euo pipefail

if [[ $(id -u) != 0 ]]; then
    echo "Configuration must be run as root." >&2
    exit 4
fi

# shellcheck source=state.sh
source @out@/libexec/pcssagent/state.sh
@out@/bin/PBEAgent stop
prepare_state
exec @out@/libexec/pcssagent/config.sh "$@"
