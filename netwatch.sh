#!/usr/bin/env bash

# ============================================================
# NetWatch v4
# Interactive local network monitor for Linux terminals
# ============================================================

set -u
set -o pipefail

# ------------------------------------------------------------
# Configuration
# ------------------------------------------------------------

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
CONFIG_FILE="${NETWATCH_CONFIG:-$SCRIPT_DIR/netwatch.conf}"

REFRESH_INTERVAL=2
LOG_DIR="$SCRIPT_DIR/logs"
COLOR_ENABLED=1
PROTOCOL_FILTER="all"
PORT_FILTER=""

LOG_FILE=""
TMP_DIR=""

MODE="monitor"

START_TIME=$(date +%s)
LAST_REFRESH=0

EVENT_COUNT=0
ALERT_COUNT=0
MAX_EVENTS=8

NOTICE=""

declare -a EVENTS=()

# ------------------------------------------------------------
# Colors
# ------------------------------------------------------------

RED=""
GREEN=""
YELLOW=""
CYAN=""
RESET=""

# ------------------------------------------------------------
# Terminal
# ------------------------------------------------------------

TTY_STATE=""
TERMINAL_READY=0

# ============================================================
# BASIC FUNCTIONS
# ============================================================

die() {
    printf '[ERROR] %s\n' "$*" >&2
    exit 1
}

trim() {
    local value="$1"

    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"

    printf '%s' "$value"
}

now_time() {
    date '+%H:%M:%S'
}

full_time() {
    date '+%Y-%m-%d %H:%M:%S'
}

duration() {
    local seconds="$1"

    printf '%02d:%02d:%02d' \
        $((seconds / 3600)) \
        $(((seconds % 3600) / 60)) \
        $((seconds % 60))
}

# ============================================================
# CONFIG
# ============================================================

load_config() {

    [[ -f "$CONFIG_FILE" ]] || return 0

    while IFS='=' read -r key value; do

        key="$(trim "$key")"
        value="$(trim "$value")"

        [[ -z "$key" ]] && continue
        [[ "$key" == \#* ]] && continue

        case "$key" in

            REFRESH_INTERVAL)
                REFRESH_INTERVAL="$value"
                ;;

            LOG_DIR)
                LOG_DIR="$value"
                ;;

            COLOR_ENABLED)
                COLOR_ENABLED="$value"
                ;;

            PROTOCOL_FILTER)
                PROTOCOL_FILTER="$value"
                ;;

            PORT_FILTER)
                PORT_FILTER="$value"
                ;;

        esac

    done < <(
        sed \
            -e 's/[[:space:]]*#.*$//' \
            -e '/^[[:space:]]*$/d' \
            "$CONFIG_FILE"
    )

    LOG_FILE="$LOG_DIR/netwatch.log"
}

validate_config() {

    if ! [[ "$REFRESH_INTERVAL" =~ ^[0-9]+$ ]] ||
       (( REFRESH_INTERVAL < 1 || REFRESH_INTERVAL > 60 )); then

        REFRESH_INTERVAL=2
    fi

    case "$COLOR_ENABLED" in
        0|1) ;;
        *) COLOR_ENABLED=1 ;;
    esac

    case "$PROTOCOL_FILTER" in
        all|tcp|udp|tcp6|udp6) ;;
        *) PROTOCOL_FILTER="all" ;;
    esac

    if [[ -n "$PORT_FILTER" ]]; then

        if ! [[ "$PORT_FILTER" =~ ^[0-9]+$ ]] ||
           (( PORT_FILTER < 1 || PORT_FILTER > 65535 )); then

            PORT_FILTER=""
        fi
    fi

    LOG_FILE="$LOG_DIR/netwatch.log"
}

# ============================================================
# TERMINAL
# ============================================================

init_colors() {

    if [[ "$COLOR_ENABLED" != "1" ]]; then
        return
    fi

    RED=$'\033[31m'
    GREEN=$'\033[32m'
    YELLOW=$'\033[33m'
    CYAN=$'\033[36m'
    RESET=$'\033[0m'
}

terminal_setup() {

    [[ -t 0 && -t 1 ]] || \
        die "NetWatch must run inside an interactive terminal."

    TTY_STATE="$(stty -g)" || \
        die "Unable to read terminal settings."

    # Same technique proven by the terminal test.
    stty -echo -icanon min 0 time 1

    # Hide cursor.
    printf '\033[?25l'

    TERMINAL_READY=1
}

terminal_restore() {

    if (( TERMINAL_READY == 1 )); then
        stty "$TTY_STATE" 2>/dev/null || stty sane 2>/dev/null || true
        TERMINAL_READY=0
    fi

    printf '\033[0m'
    printf '\033[?25h'
}

cleanup() {

    terminal_restore

    if [[ -n "$TMP_DIR" && -d "$TMP_DIR" ]]; then
        rm -rf "$TMP_DIR" 2>/dev/null || true
    fi

    printf '\n'
}

exit_program() {
    exit 0
}

trap exit_program INT TERM
trap cleanup EXIT

# ============================================================
# DEPENDENCIES
# ============================================================

check_dependencies() {

    local cmd

    for cmd in bash ss ip awk sed sort date mktemp stty; do

        if ! command -v "$cmd" >/dev/null 2>&1; then

            printf '[ERROR] Missing command: %s\n' "$cmd" >&2
            return 1
        fi

    done
}

# ============================================================
# LOGGING / EVENTS
# ============================================================

add_event() {

    local type="$1"
    local message="$2"

    EVENTS+=("[$(now_time)] [$type] $message")

    if ((${#EVENTS[@]} > MAX_EVENTS)); then
        EVENTS=("${EVENTS[@]:1}")
    fi

    ((EVENT_COUNT++))

    printf '%s [%s] %s\n' \
        "$(full_time)" \
        "$type" \
        "$message" >> "$LOG_FILE"
}

# ============================================================
# NETWORK PARSING
# ============================================================

get_port() {

    local endpoint="$1"

    if [[ "$endpoint" == \[*\]:* ]]; then
        printf '%s' "${endpoint##*:}"
    elif [[ "$endpoint" == *:* ]]; then
        printf '%s' "${endpoint##*:}"
    fi
}

get_address() {

    local endpoint="$1"

    if [[ "$endpoint" == \[*\]:* ]]; then

        endpoint="${endpoint#\[}"
        endpoint="${endpoint%\]:*}"

        printf '%s' "$endpoint"

    else

        local port
        port="$(get_port "$endpoint")"

        if [[ -n "$port" ]]; then
            endpoint="${endpoint%:"$port"}"
        fi

        printf '%s' "$endpoint"
    fi
}

protocol_match() {

    local proto="$1"

    case "$PROTOCOL_FILTER" in

        all)
            return 0
            ;;

        tcp)
            [[ "$proto" == "tcp" || "$proto" == "tcp6" ]]
            ;;

        udp)
            [[ "$proto" == "udp" || "$proto" == "udp6" ]]
            ;;

        tcp6)
            [[ "$proto" == "tcp6" ]]
            ;;

        udp6)
            [[ "$proto" == "udp6" ]]
            ;;

        *)
            return 1
            ;;

    esac
}

port_match() {

    local local_addr="$1"
    local remote_addr="${2:-}"

    [[ -z "$PORT_FILTER" ]] && return 0

    [[ "$(get_port "$local_addr")" == "$PORT_FILTER" ||
       "$(get_port "$remote_addr")" == "$PORT_FILTER" ]]
}

process_info() {

    local line="$1"

    local process="-"
    local pid="-"

    if [[ "$line" =~ users:\(\(\"([^\"]+)\" ]]; then
        process="${BASH_REMATCH[1]}"
    fi

    if [[ "$line" =~ pid=([0-9]+) ]]; then
        pid="${BASH_REMATCH[1]}"
    fi

    printf '%s\t%s\n' "$process" "$pid"
}

# ============================================================
# SNAPSHOTS
# ============================================================

capture_connections() {

    local output="$1"

    : > "$output"

    while IFS= read -r line; do

        [[ -z "$line" ]] && continue

        local proto state local_addr remote_addr
        local process pid key

        read -r \
            proto \
            state \
            _ \
            _ \
            local_addr \
            remote_addr \
            _ <<< "$line"

        [[ -z "${proto:-}" ]] && continue
        [[ -z "${local_addr:-}" ]] && continue
        [[ -z "${remote_addr:-}" ]] && continue

        protocol_match "$proto" || continue
        port_match "$local_addr" "$remote_addr" || continue

        IFS=$'\t' read -r process pid < <(
            process_info "$line"
        )

        # Connection identity deliberately excludes state.
        key="$proto|$local_addr|$remote_addr"

        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
            "$key" \
            "$proto" \
            "$local_addr" \
            "$remote_addr" \
            "$state" \
            "$process" \
            "$pid"

    done < <(
        ss -H -tunap 2>/dev/null
    ) |
    sort -t $'\t' -k1,1 -u > "$output"
}

capture_ports() {

    local output="$1"

    : > "$output"

    while IFS= read -r line; do

        [[ -z "$line" ]] && continue

        local proto state local_addr
        local port address process pid key

        read -r \
            proto \
            state \
            _ \
            _ \
            local_addr \
            _ \
            _ <<< "$line"

        [[ -z "${proto:-}" ]] && continue
        [[ -z "${local_addr:-}" ]] && continue

        protocol_match "$proto" || continue

        case "$proto" in

            tcp|tcp6)
                [[ "$state" == "LISTEN" ]] || continue
                ;;

            udp|udp6)
                [[ "$state" == "UNCONN" ]] || continue
                ;;

            *)
                continue
                ;;

        esac

        port="$(get_port "$local_addr")"

        [[ -z "$port" ]] && continue

        port_match "$local_addr" "$local_addr" || continue

        address="$(get_address "$local_addr")"

        IFS=$'\t' read -r process pid < <(
            process_info "$line"
        )

        key="$proto|$local_addr"

        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
            "$key" \
            "$proto" \
            "$address" \
            "$port" \
            "$process" \
            "$pid" \
            "$local_addr"

    done < <(
        ss -H -ltnup 2>/dev/null
    ) |
    sort -t $'\t' -k1,1 -u > "$output"
}

capture_interfaces() {

    local output="$1"

    ip -brief address 2>/dev/null |
    awk '
    {
        iface=$1
        addresses=""

        for (i=3; i<=NF; i++) {

            if ($i == "UP" ||
                $i == "DOWN" ||
                $i == "UNKNOWN" ||
                $i == "LOWER_UP" ||
                $i == "NO-CARRIER") {
                continue
            }

            if (addresses != "")
                addresses=addresses " "

            addresses=addresses $i
        }

        printf "%s\t%s\n", iface, addresses
    }
    ' > "$output"
}

# ============================================================
# SNAPSHOT COMPARISON
# ============================================================

compare_connections() {

    local old="$1"
    local new="$2"

    [[ -f "$old" ]] || return
    [[ -f "$new" ]] || return

    awk -F '\t' '
    NR == FNR {
        old[$1] = $0
        next
    }

    !($1 in old) {
        print
    }
    ' "$old" "$new" |
    while IFS=$'\t' read -r key proto local remote state process pid; do

        add_event "+" \
            "NEW_CONNECTION $proto $process PID=$pid $local -> $remote"

        ((ALERT_COUNT++))

    done

    awk -F '\t' '
    NR == FNR {
        current[$1] = 1
        next
    }

    !($1 in current) {
        print
    }
    ' "$new" "$old" |
    while IFS=$'\t' read -r key proto local remote state process pid; do

        add_event "-" \
            "CLOSED_CONNECTION $proto $process PID=$pid $local -> $remote"

    done
}

compare_ports() {

    local old="$1"
    local new="$2"

    [[ -f "$old" ]] || return
    [[ -f "$new" ]] || return

    awk -F '\t' '
    NR == FNR {
        old[$1] = $0
        next
    }

    !($1 in old) {
        print
    }
    ' "$old" "$new" |
    while IFS=$'\t' read -r key proto address port process pid local; do

        add_event "+" \
            "NEW_PORT $proto $address:$port $process PID=$pid"

        ((ALERT_COUNT++))

    done

    awk -F '\t' '
    NR == FNR {
        current[$1] = 1
        next
    }

    !($1 in current) {
        print
    }
    ' "$new" "$old" |
    while IFS=$'\t' read -r key proto address port process pid local; do

        add_event "-" \
            "CLOSED_PORT $proto $address:$port $process PID=$pid"

    done
}

refresh_data() {

    cp "$TMP_DIR/connections.current" \
       "$TMP_DIR/connections.old"

    cp "$TMP_DIR/ports.current" \
       "$TMP_DIR/ports.old"

    capture_connections \
        "$TMP_DIR/connections.current"

    capture_ports \
        "$TMP_DIR/ports.current"

    capture_interfaces \
        "$TMP_DIR/interfaces.current"

    compare_connections \
        "$TMP_DIR/connections.old" \
        "$TMP_DIR/connections.current"

    compare_ports \
        "$TMP_DIR/ports.old" \
        "$TMP_DIR/ports.current"

    LAST_REFRESH=$(date +%s)
}

# ============================================================
# SCREEN
# ============================================================

move_cursor() {

    local row="$1"
    local col="$2"

    printf '\033[%d;%dH' "$row" "$col"
}

clear_line() {

    printf '\033[2K'
}

write_at() {

    local row="$1"
    local col="$2"
    local text="$3"

    move_cursor "$row" "$col"
    clear_line
    printf '%s' "$text"
}

fit() {

    local text="$1"
    local width="$2"

    if (( ${#text} > width )); then
        printf '%s' "${text:0:width-3}..."
    else
        printf '%-*s' "$width" "$text"
    fi
}

# ============================================================
# STATIC SCREEN
# ============================================================

draw_static_screen() {

    # Only executed when changing mode or first startup.

    printf '\033[2J'
    printf '\033[H'

    printf '╔══════════════════════════════════════════════════════════════════════════════╗\n'
    printf '║                           NETWATCH NETWORK MONITOR                           ║\n'
    printf '╠══════════════════════════════════════════════════════════════════════════════╣\n'
    printf '║ Status:                                                                      ║\n'
    printf '║ Connections:                                                                 ║\n'
    printf '║ Filter:                                                                      ║\n'
    printf '╠══════════════════════════════════════════════════════════════════════════════╣\n'

    case "$MODE" in

        monitor|connections)

            printf '║ PROTO  LOCAL              REMOTE              STATE       PROCESS      PID    ║\n'
            printf '║------------------------------------------------------------------------------║\n'

            for ((i=0; i<12; i++)); do
                printf '║                                                                              ║\n'
            done

            ;;

        ports)

            printf '║ PROTO  ADDRESS                         PORT     PROCESS         PID           ║\n'
            printf '║------------------------------------------------------------------------------║\n'

            for ((i=0; i<12; i++)); do
                printf '║                                                                              ║\n'
            done

            ;;

        interfaces)

            printf '║ INTERFACE       ADDRESSES                                                    ║\n'
            printf '║------------------------------------------------------------------------------║\n'

            for ((i=0; i<12; i++)); do
                printf '║                                                                              ║\n'
            done

            ;;

        logs)

            printf '║ LOG FILE                                                                      ║\n'
            printf '║------------------------------------------------------------------------------║\n'

            for ((i=0; i<12; i++)); do
                printf '║                                                                              ║\n'
            done

            ;;

    esac

    printf '╠══════════════════════════════════════════════════════════════════════════════╣\n'
    printf '║ RECENT EVENTS                                                                 ║\n'

    for ((i=0; i<MAX_EVENTS; i++)); do
        printf '║                                                                              ║\n'
    done

    printf '╚══════════════════════════════════════════════════════════════════════════════╝\n'
    printf '\n'
    printf '[M] Monitor  [C] Connections  [P] Ports  [I] Interfaces  [F] Filter  [R] Refresh  [L] Logs  [Q] Quit'

    # Leave cursor at the top.
    move_cursor 1 1
}

# ============================================================
# HEADER UPDATE
# ============================================================

update_header() {

    local runtime
    local connections
    local ports

    runtime="$(
        duration \
            $(( $(date +%s) - START_TIME ))
    )"

    connections=$(wc -l < "$TMP_DIR/connections.current")
    ports=$(wc -l < "$TMP_DIR/ports.current")

    write_at 4 1 \
        "║ Status: ${GREEN}● MONITORING${RESET}  Started: $(date -d "@$START_TIME" '+%H:%M:%S' 2>/dev/null || echo '--:--:--')  Runtime: $runtime  Refresh: ${REFRESH_INTERVAL}s       ║"

    write_at 5 1 \
        "║ Connections: $(fit "$connections" 5) Listening: $(fit "$ports" 5) Events: $(fit "$EVENT_COUNT" 5) Alerts: $(fit "$ALERT_COUNT" 5) Updated: $(now_time) ║"

    write_at 6 1 \
        "║ Filter: protocol=$(fit "$PROTOCOL_FILTER" 6) port=$(fit "${PORT_FILTER:-all}" 8) mode=$(fit "$MODE" 12)                              ║"
}

# ============================================================
# CONTENT UPDATE
# ============================================================

clear_content_rows() {

    local start="$1"
    local count="$2"

    local i

    for ((i=0; i<count; i++)); do
        write_at "$((start+i))" 1 \
            "║                                                                              ║"
    done
}

update_connections_screen() {

    clear_content_rows 9 12

    local row=9
    local count=0

    while IFS=$'\t' read -r \
        key proto local remote state process pid; do

        ((count++))

        (( count > 12 )) && break

        local line

        line=$(printf \
            '║ %-6s %-18.18s %-18.18s %-11s %-12.12s %-6s ║' \
            "$proto" \
            "$local" \
            "$remote" \
            "$state" \
            "$process" \
            "$pid")

        write_at "$row" 1 "$line"

        ((row++))

    done < "$TMP_DIR/connections.current"

    if (( count == 0 )); then
        write_at 9 1 \
            '║ No active connections matching current filters.                          ║'
    fi
}

update_ports_screen() {

    clear_content_rows 9 12

    local row=9
    local count=0

    while IFS=$'\t' read -r \
        key proto address port process pid local; do

        ((count++))

        (( count > 12 )) && break

        local line

        line=$(printf \
            '║ %-6s %-31.31s %-8s %-15.15s %-13s ║' \
            "$proto" \
            "$address" \
            "$port" \
            "$process" \
            "$pid")

        write_at "$row" 1 "$line"

        ((row++))

    done < "$TMP_DIR/ports.current"

    if (( count == 0 )); then
        write_at 9 1 \
            '║ No listening ports matching current filters.                             ║'
    fi
}

update_interfaces_screen() {

    clear_content_rows 9 12

    local row=9
    local count=0

    while IFS=$'\t' read -r interface addresses; do

        ((count++))

        (( count > 12 )) && break

        local line

        line=$(printf \
            '║ %-15.15s %-60.60s ║' \
            "$interface" \
            "$addresses")

        write_at "$row" 1 "$line"

        ((row++))

    done < "$TMP_DIR/interfaces.current"

    if (( count == 0 )); then
        write_at 9 1 \
            '║ No network interfaces found.                                             ║'
    fi
}

update_logs_screen() {

    clear_content_rows 9 12

    local row=9

    if [[ ! -s "$LOG_FILE" ]]; then

        write_at 9 1 \
            '║ No log entries yet.                                                       ║'

        return
    fi

    while IFS= read -r line; do

        (( row > 20 )) && break

        line="${line:0:76}"

        write_at "$row" 1 \
            "║ $(printf '%-76s' "$line") ║"

        ((row++))

    done < <(tail -n 12 "$LOG_FILE")
}

# ============================================================
# EVENTS UPDATE
# ============================================================

update_events() {

    local row=22
    local event

    for ((i=0; i<MAX_EVENTS; i++)); do

        write_at "$row" 1 \
            '║                                                                              ║'

        ((row++))

    done

    row=22

    if ((${#EVENTS[@]} == 0)); then

        write_at "$row" 1 \
            '║ [*] Monitoring network...                                                 ║'

        return
    fi

    for event in "${EVENTS[@]}"; do

        (( row > 29 )) && break

        write_at "$row" 1 \
            "║ $(printf '%-76s' "${event:0:76}") ║"

        ((row++))
    done
}

# ============================================================
# SCREEN UPDATE
# ============================================================

update_screen() {

    update_header

    case "$MODE" in

        monitor|connections)
            update_connections_screen
            ;;

        ports)
            update_ports_screen
            ;;

        interfaces)
            update_interfaces_screen
            ;;

        logs)
            update_logs_screen
            ;;

    esac

    update_events
}

# ============================================================
# MODE CHANGE
# ============================================================

change_mode() {

    local new_mode="$1"

    MODE="$new_mode"

    draw_static_screen
    update_screen
}

# ============================================================
# INTERACTIVE INPUT
# ============================================================

read_user_input() {

    local prompt="$1"

    # Temporarily restore normal terminal input.
    stty "$TTY_STATE"

    printf '\033[?25h'
    printf '\n%s' "$prompt"

    local value
    IFS= read -r value

    printf '\033[?25l'

    stty -echo -icanon min 0 time 1

    REPLY="$value"
}

filter_menu() {

    local protocol
    local port

    read_user_input \
        "Protocol (all/tcp/udp/tcp6/udp6): "

    protocol="$REPLY"

    case "$protocol" in
        all|tcp|udp|tcp6|udp6)
            ;;
        *)
            NOTICE="Invalid protocol."
            return
            ;;
    esac

    read_user_input \
        "Port (blank = all): "

    port="$REPLY"

    if [[ -n "$port" ]] &&
       ! [[ "$port" =~ ^[0-9]+$ ]]; then

        NOTICE="Invalid port."
        return
    fi

    if [[ -n "$port" ]] &&
       (( port < 1 || port > 65535 )); then

        NOTICE="Port must be between 1 and 65535."
        return
    fi

    PROTOCOL_FILTER="$protocol"
    PORT_FILTER="$port"

    capture_connections "$TMP_DIR/connections.current"
    capture_ports "$TMP_DIR/ports.current"

    add_event "*" \
        "FILTER_CHANGED protocol=$PROTOCOL_FILTER port=${PORT_FILTER:-all}"

    NOTICE="Filter updated."
}

refresh_menu() {

    local interval

    read_user_input \
        "Refresh interval (1-60 seconds): "

    interval="$REPLY"

    if [[ "$interval" =~ ^[0-9]+$ ]] &&
       (( interval >= 1 && interval <= 60 )); then

        REFRESH_INTERVAL="$interval"

        add_event "*" \
            "REFRESH_INTERVAL_CHANGED $interval"

        NOTICE="Refresh interval changed."

    else

        NOTICE="Invalid refresh interval."
    fi
}

handle_key() {

    local key="$1"

    case "$key" in

        m|M)
            change_mode monitor
            ;;

        c|C)
            change_mode connections
            ;;

        p|P)
            change_mode ports
            ;;

        i|I)
            change_mode interfaces
            ;;

        l|L)
            change_mode logs
            ;;

        f|F)
            filter_menu
            update_screen
            ;;

        r|R)
            refresh_menu
            update_screen
            ;;

        q|Q)
            exit_program
            ;;

        $'\x03')
            exit_program
            ;;

    esac
}

# ============================================================
# INITIALIZATION
# ============================================================

initial_data() {

    capture_connections \
        "$TMP_DIR/connections.current"

    capture_ports \
        "$TMP_DIR/ports.current"

    capture_interfaces \
        "$TMP_DIR/interfaces.current"

    cp "$TMP_DIR/connections.current" \
       "$TMP_DIR/connections.old"

    cp "$TMP_DIR/ports.current" \
       "$TMP_DIR/ports.old"

    LAST_REFRESH=$(date +%s)
}

# ============================================================
# MAIN LOOP
# ============================================================

main() {

    load_config
    validate_config
    init_colors

    check_dependencies || exit 1

    mkdir -p "$LOG_DIR" || \
        die "Cannot create log directory."

    TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/netwatch.XXXXXX")" || \
        die "Cannot create temporary directory."

    terminal_setup

    initial_data

    add_event "*" \
        "NETWATCH_STARTED protocol=$PROTOCOL_FILTER port=${PORT_FILTER:-all}"

    # Draw the interface ONLY ONCE initially.
    draw_static_screen
    update_screen

    while true; do

        # ----------------------------------------------------
        # Read keyboard.
        #
        # The terminal test proved this mechanism works.
        # ----------------------------------------------------

        local key=""

        if IFS= read -r -n 1 key; then
            handle_key "$key"
            continue
        fi

        # ----------------------------------------------------
        # Check refresh timer.
        # ----------------------------------------------------

        local current_time
        current_time=$(date +%s)

        if (( current_time - LAST_REFRESH >= REFRESH_INTERVAL )); then

            cp "$TMP_DIR/connections.current" \
               "$TMP_DIR/connections.old"

            cp "$TMP_DIR/ports.current" \
               "$TMP_DIR/ports.old"

            capture_connections \
                "$TMP_DIR/connections.current"

            capture_ports \
                "$TMP_DIR/ports.current"

            capture_interfaces \
                "$TMP_DIR/interfaces.current"

            compare_connections \
                "$TMP_DIR/connections.old" \
                "$TMP_DIR/connections.current"

            compare_ports \
                "$TMP_DIR/ports.old" \
                "$TMP_DIR/ports.current"

            LAST_REFRESH="$current_time"

            update_screen
        fi

    done
}

main "$@"
