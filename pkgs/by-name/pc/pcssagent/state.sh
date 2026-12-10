#!/usr/bin/env bash

export PCSSAGENT_HOME="${PCSSAGENT_HOME:-/var/lib/pcssagent}"
export PCSSAGENT_PID_FILE="${PCSSAGENT_PID_FILE:-$PCSSAGENT_HOME/pbeagent.pid}"

prepare_state() {
    umask 077
    mkdir -p "$PCSSAGENT_HOME"
    cd "$PCSSAGENT_HOME" || return
    mkdir -p log temp

    # Preserve writable state and refresh links to packaged files on upgrades.
    local path name
    for path in @out@/share/pcssagent/*; do
        name=${path##*/}
        case "$name" in
            etc | comps.m11 | pcssconfig.ini | pcssconfig_backup.ini | cmdfiles)
                if [[ ! -e $name ]]; then
                    cp -r "$path" "$name"
                    chmod -R u+rwX "$name"
                fi
                ;;
            log) ;;
            *) ln -sfnT "$path" "$name" ;;
        esac
    done
}
