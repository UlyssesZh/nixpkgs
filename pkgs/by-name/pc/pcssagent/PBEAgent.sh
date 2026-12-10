#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=state.sh
source @out@/libexec/pcssagent/state.sh

case ${1-} in
    start | stop | restart)
        if [[ $(id -u) != 0 ]]; then
            exit 4
        fi
        umask 077
        mkdir -p "$(dirname "$PCSSAGENT_PID_FILE")"
        exec 9>"$PCSSAGENT_PID_FILE.lock"
        flock 9
        ;;
    status) ;;
    *)
        echo "Usage $0 {start|stop|restart|status}"
        exit 2
        ;;
esac

running() {
    # Check identity as well as liveness so a stale PID cannot kill another process.
    [[ -r $PCSSAGENT_PID_FILE ]] &&
        read -r pid < "$PCSSAGENT_PID_FILE" &&
        [[ $pid =~ ^[0-9]+$ ]] &&
        [[ /proc/$pid/cwd -ef $PCSSAGENT_HOME ]] &&
        grep -zFxq -- '-Dpicard.main.thread=blocking' "/proc/$pid/cmdline" 2>/dev/null
}

start() {
    if running; then
        echo "Process Already Running."
        return 0
    fi
    prepare_state
    (
        exec @java@ -Dpicard.main.thread=blocking -Djava.io.tmpdir=temp \
            -Djava.library.path=@out@/share/pcssagent/lib/linux64 \
            -classpath 'lib/*:Resources/*:comp/*' \
            com.apcc.m11.application.PicardApplication
    ) </dev/null >/dev/null 2>&1 9>&- &
    echo "$!" > "$PCSSAGENT_PID_FILE"
}

stop() {
    if running; then
        kill "$pid"
        for ((attempt = 0; attempt < 300; attempt++)); do
            if ! running; then
                break
            fi
            sleep 0.1
        done
        if running; then
            echo "Timed out waiting for PowerChute to stop." >&2
            return 1
        fi
    fi
    rm -f "$PCSSAGENT_PID_FILE"
}

case $1 in
    start) start ;;
    stop) stop ;;
    restart) stop && start ;;
    status)
        if running; then
            echo "Running."
        else
            echo "Stopped."
            exit 3
        fi
        ;;
esac
