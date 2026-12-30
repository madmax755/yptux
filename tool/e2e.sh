#!/usr/bin/env bash
# Drives the real release build against the fake YPT server and checks what the
# server was asked to do. Needs Xvfb, dbus-run-session, xdotool, curl, python3
# and gdbus or busctl; uses openbox if present.
#
#   tool/e2e.sh [path/to/bundle/yptux]
#
# FAKE_SERVER=<compiled tool/fake_server.dart> skips compiling it. Everything
# runs in a throwaway HOME on a private session bus and display.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)

if [ -z "${E2E_PART:-}" ]; then
    # Side by side: the offline part mostly waits.
    if [ -z "${FAKE_SERVER:-}" ]; then
        compiled=$(mktemp -d /tmp/yptux-e2e.XXXXXX)
        trap 'rm -rf "$compiled"' EXIT
        export FAKE_SERVER=$compiled/fake_server
        dart compile exe "$root/tool/fake_server.dart" -o "$FAKE_SERVER" >/dev/null
    fi
    E2E_PART=main "$0" "$@" &
    main=$!
    status=0
    E2E_PART=offline "$0" "$@" || status=$?
    wait "$main" || status=$?
    exit "$status"
fi

if [ -z "${E2E_DIR:-}" ]; then
    app=$(realpath "${1:-$root/build/linux/x64/release/bundle/yptux}")
    [ -x "$app" ] || {
        echo "e2e: no build at $app (flutter build linux --release)" >&2
        exit 1
    }
    E2E_DIR=$(mktemp -d /tmp/yptux-e2e.XXXXXX)
    export E2E_DIR
    trap 'rm -rf "$E2E_DIR"' EXIT
    export HOME=$E2E_DIR/home
    export XDG_CONFIG_HOME=$HOME/config XDG_DATA_HOME=$HOME/data
    export XDG_STATE_HOME=$HOME/state XDG_CACHE_HOME=$HOME/cache
    export XDG_RUNTIME_DIR=$E2E_DIR/run
    mkdir -p "$HOME" "$XDG_RUNTIME_DIR"
    chmod 700 "$XDG_RUNTIME_DIR"
    # No service files: nothing (a keyring, say) can be started behind our back.
    cat >"$E2E_DIR/bus.conf" <<'CONF'
<busconfig>
  <type>session</type>
  <listen>unix:tmpdir=/tmp</listen>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
CONF
    status=0
    dbus-run-session --config-file="$E2E_DIR/bus.conf" -- "$0" "$app" || status=$?
    exit "$status"
fi

app=$1
log=$E2E_DIR/app.log
pids=()
app_pid=
cleanup() {
    kill -9 $app_pid "${pids[@]}" 2>/dev/null || true
}
trap cleanup EXIT

fail() {
    echo "e2e: FAIL: $1" >&2
    echo "--- requests" >&2
    study >&2 || true
    echo "--- app output" >&2
    tail -n 20 "$log" >&2 || true
    exit 1
}

# wait_for "what" command...: retries for 10 seconds.
wait_for() {
    local what=$1
    shift
    for _ in $(seq 100); do
        "$@" >/dev/null 2>&1 && return 0
        sleep 0.1
    done
    fail "timed out waiting for $what"
}

exec 3>"$E2E_DIR/display"
Xvfb -displayfd 3 -screen 0 1280x860x24 >/dev/null 2>&1 &
pids+=($!)
wait_for "Xvfb" test -s "$E2E_DIR/display"
DISPLAY=:$(cat "$E2E_DIR/display")
export DISPLAY
if command -v openbox >/dev/null; then
    openbox >/dev/null 2>&1 &
    pids+=($!)
    sleep 0.5
fi

port=$(python3 -I -c 'import socket
s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
export YPTUX_API_BASE=http://127.0.0.1:$port
"$FAKE_SERVER" --port "$port" >"$E2E_DIR/fake.log" 2>&1 &
pids+=($!)
wait_for "the fake server" curl -sf "$YPTUX_API_BASE/__fake/log"

fake() {
    curl -sf -X POST "$YPTUX_API_BASE/__fake/$1" -d "$2" >/dev/null
}
requests() {
    curl -sf -o "$E2E_DIR/requests.json" "$YPTUX_API_BASE/__fake/log" || return
    python3 -I -c '
import json, sys
for r in json.load(open(sys.argv[1]))["requests"]:
    print(r["method"], r["path"].split("?")[0], (r["body"] or {}).get("subject", ""))' \
        "$E2E_DIR/requests.json"
}
study() {
    requests | sed -nE "s,^POST /study/(start|stop) ,\1 ,p; s,^POST /logs/v2/study/manual ,manual ,p"
}
count() {
    requests | grep -c -- "$1" || true
}

# expect "verb subject"...: the timer requests since the last call, in order.
seen=0
expect() {
    local wanted
    wanted=$([ $# = 0 ] || printf '%s\n' "$@")
    for _ in $(seq 100); do
        [ "$(study | tail -n +$((seen + 1)))" = "$wanted" ] && break
        sleep 0.1
    done
    [ "$(study | tail -n +$((seen + 1)))" = "$wanted" ] ||
        fail "expected requests: ${wanted//$'\n'/, }"
    seen=$((seen + $#))
}

window() {
    xdotool search --onlyvisible --name '^yptux$' 2>/dev/null | tail -n 1 | grep .
}

launch() {
    "$app" >>"$log" 2>&1 &
    app_pid=$!
    wait_for "the window" window
}

# Ready once the signed-in app has read today and drawn it.
relaunch() {
    local before
    before=$(count 'GET /logs/day')
    launch
    wait_for "the day log" sh -c "[ \$(curl -s $YPTUX_API_BASE/__fake/log | grep -o '/logs/day' | wc -l) -gt $before ]"
    sleep 1
    focus
}

focus() {
    xdotool windowactivate --sync "$(window)" 2>/dev/null ||
        xdotool windowfocus --sync "$(window)"
}

press() {
    xdotool key --clearmodifiers "$1"
    # Long enough to tell slices apart and for none to be negligible.
    sleep "${2:-1.2}"
}

# The app must be gone, successfully, within 5 seconds.
exits() {
    for _ in $(seq 50); do
        kill -0 "$app_pid" 2>/dev/null || break
        sleep 0.1
    done
    kill -0 "$app_pid" 2>/dev/null && fail "$1: the app did not exit"
    local status=0
    wait "$app_pid" 2>/dev/null || status=$?
    # 127: started by yptuxctl, so not ours to ask.
    [ "$status" = 0 ] || [ "$status" = 127 ] || fail "$1: exit status $status"
}

ctl() {
    "$root/packaging/yptuxctl" "$@"
}

echo "e2e: sign in"
launch
sleep 2
focus
# Flutter applies typed text later than it handles Tab and Return, so a pause
# keeps the last characters in their own field on a loaded machine.
xdotool type --delay 20 demo@example.com
sleep 0.5
xdotool key Tab
xdotool type --delay 20 wrong-password
sleep 0.5
xdotool key Return
wait_for "the rejected sign-in" sh -c "curl -s $YPTUX_API_BASE/__fake/log | grep -q sign-in-jwt"
# Nothing outside the app shows that the error is on screen; be generous.
sleep 2
# The password is focused and selected after a failure: typing replaces it.
xdotool type --delay 20 demo
sleep 0.5
xdotool key Return
wait_for "the day log" sh -c "curl -s $YPTUX_API_BASE/__fake/log | grep -q /logs/day"
sleep 1.5

if [ "$E2E_PART" = offline ]; then
    echo "e2e: offline time is sent once"
    fake fail '{"mode":"drop"}'
    press 3 2
    press s
    fake fail '{"mode":"none"}'
    # The dropped start is in the server's log too.
    expect "start English"
    # It may still arrive, so for a minute the time must not be sent as well.
    press ctrl+r 3
    expect
    sleep 60
    press ctrl+r 2
    press ctrl+r 2
    expect "manual English"
    echo "e2e: PASS offline"
    exit 0
fi

echo "e2e: start, pause, resume, switch, stop"
press 1
press space
press space
press 2
press s
expect "start Mathematics" "stop Mathematics" "start Mathematics" \
    "stop Mathematics" "start Physics" "stop Physics"

echo "e2e: yptuxctl"
ctl toggle
ctl status | grep -q '"state":"running"' || fail "status is not running"
sleep 1.2
ctl stop
ctl status | grep -q '"state":"idle"' || fail "status is not idle"
expect "start Physics" "stop Physics"

echo "e2e: the status file for desktop widgets"
status_file=$XDG_RUNTIME_DIR/yptux.json
in_status() {
    wait_for "$1 in the status file" grep -q "$1" "$status_file"
}
in_status '"state":"idle"'
subject=$(sed 's/.*"id":\([0-9]*\),"title":"Physics".*/\1/' "$status_file")
ctl start "$subject"
in_status '"state":"running","active":'"$subject"',"subject":"Physics"'
sleep 1.2
# Again: the running subject keeps running.
ctl start "$subject"
ctl stop
in_status '"state":"idle"'
expect "start Physics" "stop Physics"

echo "e2e: a second launch hands over"
timeout 10 "$app" >>"$log" 2>&1 || fail "second instance did not exit cleanly"

echo "e2e: kill -9, then the session continues"
press 4
expect "start History"
kill -9 "$app_pid"
wait "$app_pid" 2>/dev/null || true
relaunch
ctl status | grep -q '"state":"running","subject":"History"' ||
    fail "the session was not restored"
kill -9 "$app_pid"
wait "$app_pid" 2>/dev/null || true
YPTUX=$app ctl toggle
ctl status | grep -q '"state":"running","subject":"History"' ||
    fail "the hotkey did not leave the restored session running"
# The crash left the old file behind.
wait_for "a fresh status file" sh -c "! grep -q '\"pid\":$app_pid,' '$status_file'"
app_pid=$(sed 's/.*"pid":\([0-9]*\).*/\1/' "$status_file")
ctl show
wait_for "the window" window
focus

echo "e2e: Ctrl+Q while running"
xdotool key --clearmodifiers ctrl+q
exits "Ctrl+Q"
expect "stop History"

echo "e2e: closing the window while running"
relaunch
press 5
if command -v openbox >/dev/null; then
    xdotool key --clearmodifiers alt+F4
else
    xdotool key --clearmodifiers ctrl+q
fi
exits "close"
expect "start Programming" "stop Programming"

echo "e2e: SIGTERM while running"
relaunch
press 6
kill -TERM "$app_pid"
exits "SIGTERM"
expect "start Reading" "stop Reading"
[ ! -e "$status_file" ] || fail "the status file outlived the app"

echo "e2e: a hotkey starts yptux in the background"
YPTUX=$app ctl toggle
in_status '"state":"running"'
background=$(sed 's/.*"pid":\([0-9]*\).*/\1/' "$status_file")
pids+=("$background")
! window || fail "the window opened"
ctl show
wait_for "the window" window
ctl stop
expect "start Reading" "stop Reading"
kill -TERM "$background"
wait_for "the exit" sh -c "! kill -0 $background"

echo "e2e: files are private and hold no password"
loose=$(find "$XDG_CONFIG_HOME/yptux" "$XDG_DATA_HOME/yptux" "$XDG_STATE_HOME/yptux" \
    \( -type f ! -perm 600 \) -o \( -type d ! -perm 700 \))
[ -z "$loose" ] || fail "readable by others: $loose"
! grep -rq wrong-password "$HOME" "$log" || fail "a password was written down"
! grep -Eq 'JWT |eyJ|demo@example\.com' "$log" || fail "secrets in the output"

echo "e2e: PASS main"
