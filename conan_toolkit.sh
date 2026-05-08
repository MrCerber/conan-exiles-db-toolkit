#!/bin/bash
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${SCRIPT_DIR}/conan_toolkit.ini"
SQL_DIR="${SCRIPT_DIR}/sql"

C_RESET='\033[0m'
C_BOLD='\033[1m'
C_DIM='\033[2m'
C_RED='\033[0;31m'
C_GREEN='\033[0;32m'
C_YELLOW='\033[0;33m'
C_CYAN='\033[0;36m'

CURSOR_HIDE='\033[?25l'
CURSOR_SHOW='\033[?25h'
SCREEN_CLEAR='\033[2J\033[H'

cleanup_terminal() {
    printf "${CURSOR_SHOW}${C_RESET}"
    stty echo 2>/dev/null || true
}
trap cleanup_terminal EXIT INT TERM

CURRENT_LOG_FILE=""

init_log_file() {
    if [ "$LOGS_ENABLED" != "true" ]; then
        return 0
    fi
    mkdir -p "$LOG_DIR" 2>/dev/null || true
    local ts
    ts=$(date +%Y%m%d_%H%M%S)
    CURRENT_LOG_FILE="${LOG_DIR}/conan_toolkit_${ts}.log"
    {
        echo "=== Conan Exiles DB Toolkit log ==="
        echo "Started: $(date '+%Y-%m-%d %H:%M:%S')"
        echo "DB:      $DB_PATH"
        echo "Backups: $BACKUP_DIR"
        echo "==================================="
        echo ""
    } > "$CURRENT_LOG_FILE" 2>/dev/null || CURRENT_LOG_FILE=""
    find "$LOG_DIR" -name "conan_toolkit_*.log" -mtime +"${LOGS_RETENTION_DAYS}" -delete 2>/dev/null || true
}

write_log_line() {
    if [ -n "$CURRENT_LOG_FILE" ] && [ -w "$(dirname "$CURRENT_LOG_FILE")" ]; then
        echo "$1" >> "$CURRENT_LOG_FILE" 2>/dev/null || true
    fi
}

log() {
    local line="[$(date '+%Y-%m-%d %H:%M:%S')] $*"
    echo -e "$line"
    write_log_line "$(echo -e "$line" | sed 's/\x1b\[[0-9;]*m//g')"
}
err() { log "${C_RED}ERROR:${C_RESET} $*" >&2; }
warn() { log "${C_YELLOW}WARN:${C_RESET} $*"; }
ok() { log "${C_GREEN}OK:${C_RESET} $*"; }

read_ini() {
    local section="$1" key="$2" default="${3:-}"
    local value
    value=$(awk -F '=' -v section="$section" -v key="$key" '
        /^\[.*\]$/ { current = substr($0, 2, length($0)-2); next }
        current == section && $1 ~ "^[[:space:]]*"key"[[:space:]]*$" {
            sub(/^[[:space:]]+/, "", $2)
            sub(/[[:space:]]+$/, "", $2)
            print $2
            exit
        }
    ' "$CONFIG_FILE")
    echo "${value:-$default}"
}

read_key() {
    local key
    IFS= read -rsn1 key 2>/dev/null
    if [[ "$key" == $'\x1b' ]]; then
        read -rsn2 -t 0.01 key2 2>/dev/null || true
        case "$key2" in
            '[A') echo "UP" ;;
            '[B') echo "DOWN" ;;
            *) echo "ESC" ;;
        esac
    elif [[ "$key" == "" ]]; then
        echo "ENTER"
    elif [[ "$key" == " " ]]; then
        echo "SPACE"
    else
        echo "$key"
    fi
}

if [ ! -f "$CONFIG_FILE" ]; then
    err "Config file not found: $CONFIG_FILE"
    exit 1
fi

DB_PATH=$(read_ini paths db_path)
BACKUP_DIR=$(read_ini paths backup_dir)
LOG_DIR=$(read_ini paths log_dir ./logs)
SQLITE3_EXE=$(read_ini paths sqlite3_exe sqlite3)

BACKUP_ENABLED=$(read_ini backup enabled true)
BACKUP_COMPRESS=$(read_ini backup compress true)
RETENTION_DAYS=$(read_ini backup retention_days 7)

LOGS_ENABLED=$(read_ini logs enabled true)
LOGS_RETENTION_DAYS=$(read_ini logs retention_days 30)

INACTIVE_DAYS=$(read_ini criteria inactive_player_days 30)
LARGE_BUILDING_PIECES=$(read_ini criteria large_building_pieces 1000)

TOP_BUILDERS_LIMIT=$(read_ini diagnostics top_builders_limit 20)
LARGE_BUILDINGS_LIMIT=$(read_ini diagnostics large_buildings_limit 30)
INACTIVE_PLAYERS_LIMIT=$(read_ini diagnostics inactive_players_limit 30)

REQUIRE_CONFIRMATION=$(read_ini behavior require_confirmation true)

declare -A OPS_LABEL OPS_STATE OPS_FILE
declare -a OPS_ORDER

add_op() {
    local key="$1" label="$2" state="$3" file="$4"
    OPS_ORDER+=("$key")
    OPS_LABEL[$key]="$label"
    OPS_STATE[$key]="$state"
    OPS_FILE[$key]="$file"
}

load_operations() {
    OPS_ORDER=()
    add_op integrity_before  "Integrity check (before)"                  "$(read_ini operations integrity_check_before true)"           "01_integrity_before.sql"
    add_op pragmas           "Apply performance PRAGMAs"                 "$(read_ini operations apply_pragmas true)"                    "02_pragmas.sql"
    add_op stats_before      "DB stats (before)"                         "true"                                                         "03_stats_before.sql"
    add_op remove_bedrolls   "Remove bedrolls"                           "$(read_ini operations remove_bedrolls true)"                  "04_remove_bedrolls.sql"
    add_op remove_campfires  "Remove campfires"                          "$(read_ini operations remove_campfires true)"                 "05_remove_campfires.sql"
    add_op clean_orphaned    "Clean orphaned objects"                    "$(read_ini operations clean_orphaned_objects true)"           "06_clean_orphaned.sql"
    add_op remove_inactive   "Remove buildings of inactive players (${INACTIVE_DAYS}+ days)" "$(read_ini operations remove_inactive_player_buildings false)" "07_remove_inactive_buildings.sql"
    add_op remove_decay      "Remove buildings without owner (decay)"    "$(read_ini operations remove_decay_buildings true)"           "08_remove_decay.sql"
    add_op reindex           "REINDEX (rebuild indexes)"                 "$(read_ini operations reindex true)"                          "09_reindex.sql"
    add_op analyze           "ANALYZE (query planner statistics)"        "$(read_ini operations analyze true)"                          "10_analyze.sql"
    add_op vacuum            "VACUUM (defragment and shrink)"            "$(read_ini operations vacuum true)"                           "11_vacuum.sql"
    add_op stats_after       "DB stats (after)"                          "true"                                                         "12_stats_after.sql"
    add_op integrity_after   "Integrity check (after)"                   "$(read_ini operations integrity_check_after true)"            "13_integrity_after.sql"
}

print_banner() {
    echo -e "${C_CYAN}${C_BOLD}"
    echo "================================================================"
    echo "    CONAN EXILES DB TOOLKIT"
    echo "================================================================"
    echo -e "${C_RESET}"
    echo -e "${C_DIM}DB:      $DB_PATH${C_RESET}"
    echo -e "${C_DIM}Backups: $BACKUP_DIR${C_RESET}"
    echo ""
}

draw_main_menu() {
    local cursor=$1
    printf "${SCREEN_CLEAR}"
    print_banner
    echo -e "${C_BOLD}Choose action:${C_RESET}"
    echo ""
    local items=(
        "Diagnostics"
        "DB maintenance"
        "Backup only"
        "Show config"
        "Exit"
    )
    for i in "${!items[@]}"; do
        if [ "$i" -eq "$cursor" ]; then
            echo -e "  ${C_CYAN}${C_BOLD}> ${items[$i]}${C_RESET}"
        else
            echo -e "    ${items[$i]}"
        fi
    done
    echo ""
    echo -e "${C_DIM}Up/Down navigate  Enter select  Q quit${C_RESET}"
}

main_menu() {
    local cursor=0
    local items_count=5
    printf "${CURSOR_HIDE}"
    while true; do
        draw_main_menu "$cursor"
        local key
        key=$(read_key)
        case "$key" in
            UP)    cursor=$(( (cursor - 1 + items_count) % items_count )) ;;
            DOWN)  cursor=$(( (cursor + 1) % items_count )) ;;
            ENTER)
                printf "${CURSOR_SHOW}"
                case "$cursor" in
                    0) run_diagnostics; pause ;;
                    1) maintenance_menu ;;
                    2) backup_only; pause ;;
                    3) show_config; pause ;;
                    4) clear; echo "Bye."; exit 0 ;;
                esac
                printf "${CURSOR_HIDE}"
                ;;
            q|Q|ESC) printf "${CURSOR_SHOW}"; clear; echo "Bye."; exit 0 ;;
        esac
    done
}

draw_maintenance_menu() {
    local cursor=$1
    printf "${SCREEN_CLEAR}"
    print_banner
    echo -e "${C_BOLD}Choose operations to run:${C_RESET}"
    echo ""
    for i in "${!OPS_ORDER[@]}"; do
        local key="${OPS_ORDER[$i]}"
        local mark="[ ]"
        if [ "${OPS_STATE[$key]}" = "true" ]; then
            mark="[${C_GREEN}x${C_RESET}]"
        fi
        if [ "$i" -eq "$cursor" ]; then
            echo -e "  ${C_CYAN}${C_BOLD}>${C_RESET} $mark ${C_CYAN}${C_BOLD}${OPS_LABEL[$key]}${C_RESET}"
        else
            echo -e "    $mark ${OPS_LABEL[$key]}"
        fi
    done
    echo ""
    echo -e "${C_DIM}Up/Down navigate  SPACE toggle  A select all  S deselect all${C_RESET}"
    echo -e "${C_DIM}D defaults  ENTER run  Q back${C_RESET}"
}

maintenance_menu() {
    load_operations
    local cursor=0
    local items_count=${#OPS_ORDER[@]}
    printf "${CURSOR_HIDE}"
    while true; do
        draw_maintenance_menu "$cursor"
        local key
        key=$(read_key)
        case "$key" in
            UP)    cursor=$(( (cursor - 1 + items_count) % items_count )) ;;
            DOWN)  cursor=$(( (cursor + 1) % items_count )) ;;
            SPACE)
                local op_key="${OPS_ORDER[$cursor]}"
                if [ "${OPS_STATE[$op_key]}" = "true" ]; then
                    OPS_STATE[$op_key]="false"
                else
                    OPS_STATE[$op_key]="true"
                fi
                ;;
            a|A) for k in "${OPS_ORDER[@]}"; do OPS_STATE[$k]="true"; done ;;
            s|S) for k in "${OPS_ORDER[@]}"; do OPS_STATE[$k]="false"; done ;;
            d|D) load_operations ;;
            ENTER)
                printf "${CURSOR_SHOW}"
                run_maintenance
                pause
                load_operations
                printf "${CURSOR_HIDE}"
                ;;
            q|Q|ESC) printf "${CURSOR_SHOW}"; return ;;
        esac
    done
}

pause() {
    echo ""
    echo -e "${C_DIM}Press any key to continue...${C_RESET}"
    read -rsn1
}

show_config() {
    printf "${SCREEN_CLEAR}"
    print_banner
    echo -e "${C_BOLD}Current config:${C_RESET} ${CONFIG_FILE}"
    echo ""
    cat "$CONFIG_FILE"
}

check_db_locked() {
    if fuser "$DB_PATH" >/dev/null 2>&1; then
        return 0
    fi
    return 1
}

ensure_db_unlocked() {
    if check_db_locked; then
        err "DB is locked - another process is using the file"
        err "Stop the server/game and try again"
        return 1
    fi
    return 0
}

create_backup() {
    if [ "$BACKUP_ENABLED" != "true" ]; then
        warn "Backup disabled in config"
        return 0
    fi
    mkdir -p "$BACKUP_DIR"
    local ts
    ts=$(date +%Y%m%d_%H%M%S)
    local backup_file="${BACKUP_DIR}/$(basename "$DB_PATH").${ts}.bak"
    log "Creating backup: $backup_file"
    cp "$DB_PATH" "$backup_file"

    if [ "$BACKUP_COMPRESS" = "true" ]; then
        gzip "$backup_file"
        backup_file="${backup_file}.gz"
        ok "Backup compressed: $backup_file"
    else
        ok "Backup created: $backup_file"
    fi

    find "$BACKUP_DIR" -name "$(basename "$DB_PATH").*.bak*" -mtime +"${RETENTION_DAYS}" -delete 2>/dev/null || true
    log "Old backups (>${RETENTION_DAYS} days) removed"
    LAST_BACKUP="$backup_file"
}

backup_only() {
    init_log_file
    printf "${SCREEN_CLEAR}"
    print_banner
    echo -e "${C_BOLD}Creating backup${C_RESET}"
    echo ""
    if ! ensure_db_unlocked; then
        return 1
    fi
    create_backup
    [ -n "$CURRENT_LOG_FILE" ] && log "Log saved: $CURRENT_LOG_FILE"
}

run_diagnostics() {
    init_log_file
    printf "${SCREEN_CLEAR}"
    print_banner
    echo -e "${C_BOLD}Running diagnostics${C_RESET}"
    echo ""

    if [ ! -f "$DB_PATH" ]; then
        err "DB not found: $DB_PATH"
        return 1
    fi

    local tmp_db="/tmp/conan_diag_$$.db"
    local tmp_sql="/tmp/conan_diag_$$.sql"

    log "Copying DB for safe diagnostics..."
    cp "$DB_PATH" "$tmp_db"

    sed \
        -e "s/{{TOP_BUILDERS_LIMIT}}/${TOP_BUILDERS_LIMIT}/g" \
        -e "s/{{LARGE_BUILDING_PIECES}}/${LARGE_BUILDING_PIECES}/g" \
        -e "s/{{LARGE_BUILDINGS_LIMIT}}/${LARGE_BUILDINGS_LIMIT}/g" \
        -e "s/{{INACTIVE_DAYS}}/${INACTIVE_DAYS}/g" \
        -e "s/{{INACTIVE_PLAYERS_LIMIT}}/${INACTIVE_PLAYERS_LIMIT}/g" \
        "${SQL_DIR}/diagnostics.sql" > "$tmp_sql"

    if [ -n "$CURRENT_LOG_FILE" ]; then
        "$SQLITE3_EXE" "$tmp_db" < "$tmp_sql" | tee -a "$CURRENT_LOG_FILE"
    else
        "$SQLITE3_EXE" "$tmp_db" < "$tmp_sql"
    fi

    rm -f "$tmp_db" "$tmp_sql"
    ok "Diagnostics done"
    [ -n "$CURRENT_LOG_FILE" ] && log "Log saved: $CURRENT_LOG_FILE"
}

run_maintenance() {
    init_log_file
    printf "${SCREEN_CLEAR}"
    print_banner
    echo -e "${C_BOLD}Running DB maintenance${C_RESET}"
    echo ""

    local selected=()
    for key in "${OPS_ORDER[@]}"; do
        if [ "${OPS_STATE[$key]}" = "true" ]; then
            selected+=("$key")
        fi
    done

    if [ ${#selected[@]} -eq 0 ]; then
        warn "No operations selected"
        return 1
    fi

    echo -e "${C_YELLOW}The following operations will run:${C_RESET}"
    for key in "${selected[@]}"; do
        echo -e "  ${C_GREEN}x${C_RESET} ${OPS_LABEL[$key]}"
    done
    echo ""

    echo -e "${C_RED}${C_BOLD}WARNING - Before running:${C_RESET}"
    echo -e "${C_RED}  1. Stop the server or close the game${C_RESET}"
    echo -e "${C_RED}  2. Make a manual backup of the DB${C_RESET}"
    echo ""

    if [ "$REQUIRE_CONFIRMATION" = "true" ]; then
        read -rp "Server stopped and backup made? Continue? [y/N]: " confirm
        if [ "$confirm" != "y" ] && [ "$confirm" != "Y" ]; then
            warn "Cancelled by user"
            return 1
        fi
    fi

    if ! ensure_db_unlocked; then
        return 1
    fi

    LAST_BACKUP=""
    create_backup

    local size_before
    size_before=$(du -h "$DB_PATH" | cut -f1)
    log "DB size before: $size_before"

    local combined_sql="/tmp/conan_maint_$$.sql"
    : > "$combined_sql"
    for key in "${selected[@]}"; do
        local sql_file="${SQL_DIR}/${OPS_FILE[$key]}"
        if [ ! -f "$sql_file" ]; then
            warn "SQL file not found: $sql_file (skip)"
            continue
        fi
        sed \
            -e "s/{{INACTIVE_DAYS}}/${INACTIVE_DAYS}/g" \
            -e "s/{{LARGE_BUILDING_PIECES}}/${LARGE_BUILDING_PIECES}/g" \
            "$sql_file" >> "$combined_sql"
        echo "" >> "$combined_sql"
    done

    log "Running SQL operations..."
    local sql_success=0
    if [ -n "$CURRENT_LOG_FILE" ]; then
        "$SQLITE3_EXE" "$DB_PATH" < "$combined_sql" 2>&1 | tee -a "$CURRENT_LOG_FILE"
        sql_success=${PIPESTATUS[0]}
    else
        "$SQLITE3_EXE" "$DB_PATH" < "$combined_sql"
        sql_success=$?
    fi

    if [ "$sql_success" -eq 0 ]; then
        ok "Maintenance completed successfully"
    else
        err "Maintenance failed!"
        if [ -n "$LAST_BACKUP" ] && [ -f "$LAST_BACKUP" ]; then
            warn "Restoring from backup: $LAST_BACKUP"
            if [[ "$LAST_BACKUP" == *.gz ]]; then
                gunzip -c "$LAST_BACKUP" > "$DB_PATH"
            else
                cp "$LAST_BACKUP" "$DB_PATH"
            fi
            ok "DB restored from backup"
        fi
    fi

    rm -f "$combined_sql"

    local size_after
    size_after=$(du -h "$DB_PATH" | cut -f1)
    log "DB size after: $size_after"

    [ -n "$CURRENT_LOG_FILE" ] && log "Log saved: $CURRENT_LOG_FILE"

    echo ""
    echo -e "${C_GREEN}${C_BOLD}Done.${C_RESET} ${C_DIM}You can start the server/game now.${C_RESET}"
}

if [ ! -f "$DB_PATH" ]; then
    err "DB not found: $DB_PATH"
    err "Check the path in $CONFIG_FILE"
    exit 1
fi

if ! command -v "$SQLITE3_EXE" >/dev/null 2>&1; then
    err "sqlite3 not found ($SQLITE3_EXE). Install: apt install sqlite3"
    exit 1
fi

main_menu
