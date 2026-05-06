#!/bin/bash
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${SCRIPT_DIR}/conan_toolkit.ini"
SQL_DIR="${SCRIPT_DIR}/sql"

C_RESET='\033[0m'
C_BOLD='\033[1m'
C_RED='\033[0;31m'
C_GREEN='\033[0;32m'
C_YELLOW='\033[0;33m'
C_BLUE='\033[0;34m'
C_CYAN='\033[0;36m'

log() { echo -e "[$(date '+%Y-%m-%d %H:%M:%S')] $*"; }
err() { log "${C_RED}ОШИБКА:${C_RESET} $*" >&2; }
warn() { log "${C_YELLOW}ВНИМАНИЕ:${C_RESET} $*"; }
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

if [ ! -f "$CONFIG_FILE" ]; then
    err "Конфигурационный файл не найден: $CONFIG_FILE"
    exit 1
fi

SERVER_DIR=$(read_ini paths server_dir)
DB_PATH=$(read_ini paths db_path)
BACKUP_DIR=$(read_ini paths backup_dir)
SQLITE3_EXE=$(read_ini paths sqlite3_exe sqlite3)

SERVICE_NAME=$(read_ini service service_name)
SERVICE_TYPE=$(read_ini service service_type systemd)
PROCESS_NAME=$(read_ini service process_name)

BACKUP_ENABLED=$(read_ini backup enabled true)
BACKUP_COMPRESS=$(read_ini backup compress true)
RETENTION_DAYS=$(read_ini backup retention_days 7)

INACTIVE_DAYS=$(read_ini criteria inactive_player_days 30)
LARGE_BUILDING_PIECES=$(read_ini criteria large_building_pieces 1000)

TOP_BUILDERS_LIMIT=$(read_ini diagnostics top_builders_limit 20)
LARGE_BUILDINGS_LIMIT=$(read_ini diagnostics large_buildings_limit 30)
INACTIVE_PLAYERS_LIMIT=$(read_ini diagnostics inactive_players_limit 30)

REQUIRE_CONFIRMATION=$(read_ini behavior require_confirmation true)
LOG_FILE=$(read_ini behavior log_file)

declare -A OPS_LABEL
declare -A OPS_STATE
declare -A OPS_FILE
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
    add_op integrity_before  "Проверка целостности БД (до)"           "$(read_ini operations integrity_check_before true)"           "01_integrity_before.sql"
    add_op pragmas           "Применение PRAGMA для производительности" "$(read_ini operations apply_pragmas true)"                  "02_pragmas.sql"
    add_op stats_before      "Статистика БД (до)"                     "true"                                                         "03_stats_before.sql"
    add_op remove_bedrolls   "Удаление спальников"                    "$(read_ini operations remove_bedrolls true)"                  "04_remove_bedrolls.sql"
    add_op remove_campfires  "Удаление костров"                       "$(read_ini operations remove_campfires true)"                 "05_remove_campfires.sql"
    add_op clean_orphaned    "Очистка осиротевших объектов"           "$(read_ini operations clean_orphaned_objects true)"           "06_clean_orphaned.sql"
    add_op remove_inactive   "Удаление построек неактивных игроков (${INACTIVE_DAYS}+ дней)" "$(read_ini operations remove_inactive_player_buildings false)" "07_remove_inactive_buildings.sql"
    add_op remove_decay      "Удаление построек без владельца (decay)" "$(read_ini operations remove_decay_buildings true)"          "08_remove_decay.sql"
    add_op reindex           "REINDEX (перестроение индексов)"        "$(read_ini operations reindex true)"                          "09_reindex.sql"
    add_op analyze           "ANALYZE (статистика для query planner)" "$(read_ini operations analyze true)"                          "10_analyze.sql"
    add_op vacuum            "VACUUM (дефрагментация и сжатие)"       "$(read_ini operations vacuum true)"                           "11_vacuum.sql"
    add_op stats_after       "Статистика БД (после)"                  "true"                                                         "12_stats_after.sql"
    add_op integrity_after   "Проверка целостности БД (после)"        "$(read_ini operations integrity_check_after true)"            "13_integrity_after.sql"
}

print_header() {
    clear
    echo -e "${C_CYAN}${C_BOLD}"
    echo "════════════════════════════════════════════════════════════════"
    echo "    🗡️  CONAN EXILES DB TOOLKIT — главное меню"
    echo "════════════════════════════════════════════════════════════════"
    echo -e "${C_RESET}"
    echo -e "${C_BOLD}БД:${C_RESET}     $DB_PATH"
    echo -e "${C_BOLD}Сервис:${C_RESET} $SERVICE_NAME ($SERVICE_TYPE)"
    echo -e "${C_BOLD}Бэкапы:${C_RESET} $BACKUP_DIR (хранение: ${RETENTION_DAYS} дней)"
    echo ""
}

main_menu() {
    while true; do
        print_header
        echo -e "${C_BOLD}Выберите действие:${C_RESET}"
        echo ""
        echo "  1) 🔍 Диагностика (без остановки сервера)"
        echo "  2) 🧹 Обслуживание БД (с меню выбора операций)"
        echo "  3) 💾 Только создать бэкап"
        echo "  4) ⚙️  Показать текущую конфигурацию"
        echo "  5) 🚪 Выход"
        echo ""
        read -rp "Ваш выбор [1-5]: " choice
        case "$choice" in
            1) run_diagnostics; pause ;;
            2) maintenance_menu ;;
            3) backup_only; pause ;;
            4) show_config; pause ;;
            5) echo "Выход."; exit 0 ;;
            *) warn "Неверный выбор"; sleep 1 ;;
        esac
    done
}

pause() {
    echo ""
    read -rp "Нажмите Enter для продолжения..."
}

show_config() {
    print_header
    echo -e "${C_BOLD}Текущая конфигурация (${CONFIG_FILE}):${C_RESET}"
    echo ""
    cat "$CONFIG_FILE"
}

maintenance_menu() {
    load_operations
    while true; do
        print_header
        echo -e "${C_BOLD}Выберите операции для выполнения:${C_RESET}"
        echo ""
        local i=1
        for key in "${OPS_ORDER[@]}"; do
            local mark="[ ]"
            local color="$C_RESET"
            if [ "${OPS_STATE[$key]}" = "true" ]; then
                mark="${C_GREEN}[✓]${C_RESET}"
                color="$C_GREEN"
            fi
            printf "  %2d) %b %b%s%b\n" "$i" "$mark" "$color" "${OPS_LABEL[$key]}" "$C_RESET"
            i=$((i+1))
        done
        echo ""
        echo -e "  ${C_CYAN}a)${C_RESET} Выбрать всё            ${C_CYAN}n)${C_RESET} Снять все галочки"
        echo -e "  ${C_CYAN}d)${C_RESET} Сбросить к дефолту     ${C_CYAN}s)${C_RESET} ${C_BOLD}Запустить обслуживание${C_RESET}"
        echo -e "  ${C_CYAN}b)${C_RESET} Назад в главное меню"
        echo ""
        read -rp "Команда (номер для переключения / a / n / d / s / b): " cmd

        case "$cmd" in
            a)
                for key in "${OPS_ORDER[@]}"; do OPS_STATE[$key]="true"; done
                ;;
            n)
                for key in "${OPS_ORDER[@]}"; do OPS_STATE[$key]="false"; done
                ;;
            d)
                load_operations
                ;;
            s)
                run_maintenance
                pause
                load_operations
                ;;
            b)
                return
                ;;
            ''|*[!0-9]*)
                warn "Неверная команда"
                sleep 1
                ;;
            *)
                local idx=$((cmd-1))
                if [ "$idx" -ge 0 ] && [ "$idx" -lt "${#OPS_ORDER[@]}" ]; then
                    local key="${OPS_ORDER[$idx]}"
                    if [ "${OPS_STATE[$key]}" = "true" ]; then
                        OPS_STATE[$key]="false"
                    else
                        OPS_STATE[$key]="true"
                    fi
                else
                    warn "Номер вне диапазона"
                    sleep 1
                fi
                ;;
        esac
    done
}

stop_server() {
    log "Остановка сервера..."
    if [ "$SERVICE_TYPE" = "systemd" ]; then
        if systemctl is-active --quiet "$SERVICE_NAME" 2>/dev/null; then
            systemctl stop "$SERVICE_NAME"
            sleep 5
        fi
    elif [ "$SERVICE_TYPE" = "docker" ]; then
        docker stop "$SERVICE_NAME" 2>/dev/null || true
        sleep 5
    elif [ "$SERVICE_TYPE" = "process" ]; then
        pkill -f "$PROCESS_NAME" 2>/dev/null || true
        sleep 5
    fi

    for i in {1..30}; do
        if ! fuser "$DB_PATH" >/dev/null 2>&1; then
            return 0
        fi
        log "БД заблокирована, ожидание... ($i/30)"
        sleep 2
    done
    err "БД остаётся заблокированной"
    return 1
}

start_server() {
    log "Запуск сервера..."
    if [ "$SERVICE_TYPE" = "systemd" ]; then
        systemctl start "$SERVICE_NAME"
        sleep 3
        if systemctl is-active --quiet "$SERVICE_NAME"; then
            ok "Сервер запущен"
        else
            warn "Сервер не запустился, проверьте: systemctl status $SERVICE_NAME"
        fi
    elif [ "$SERVICE_TYPE" = "docker" ]; then
        docker start "$SERVICE_NAME"
        ok "Контейнер запущен"
    else
        warn "Тип сервиса '$SERVICE_TYPE' — запустите вручную"
    fi
}

create_backup() {
    if [ "$BACKUP_ENABLED" != "true" ]; then
        warn "Бэкап отключён в конфигурации"
        return 0
    fi
    mkdir -p "$BACKUP_DIR"
    local ts
    ts=$(date +%Y%m%d_%H%M%S)
    local backup_file="${BACKUP_DIR}/$(basename "$DB_PATH").${ts}.bak"
    log "Создание резервной копии: $backup_file"
    cp "$DB_PATH" "$backup_file"

    if [ "$BACKUP_COMPRESS" = "true" ]; then
        gzip "$backup_file"
        backup_file="${backup_file}.gz"
        ok "Бэкап сжат: $backup_file"
    else
        ok "Бэкап создан: $backup_file"
    fi

    find "$BACKUP_DIR" -name "$(basename "$DB_PATH").*.bak*" -mtime +"${RETENTION_DAYS}" -delete 2>/dev/null || true
    log "Старые бэкапы (>${RETENTION_DAYS} дней) удалены"
    LAST_BACKUP="$backup_file"
}

backup_only() {
    print_header
    echo -e "${C_BOLD}Создание резервной копии${C_RESET}"
    echo ""
    if ! stop_server; then
        err "Не удалось остановить сервер"
        return 1
    fi
    create_backup
    start_server
}

run_diagnostics() {
    print_header
    echo -e "${C_BOLD}Запуск диагностики${C_RESET}"
    echo ""

    if [ ! -f "$DB_PATH" ]; then
        err "БД не найдена: $DB_PATH"
        return 1
    fi

    local tmp_db="/tmp/conan_diag_$$.db"
    local tmp_sql="/tmp/conan_diag_$$.sql"

    log "Копирование БД для безопасной диагностики..."
    cp "$DB_PATH" "$tmp_db"

    sed \
        -e "s/{{TOP_BUILDERS_LIMIT}}/${TOP_BUILDERS_LIMIT}/g" \
        -e "s/{{LARGE_BUILDING_PIECES}}/${LARGE_BUILDING_PIECES}/g" \
        -e "s/{{LARGE_BUILDINGS_LIMIT}}/${LARGE_BUILDINGS_LIMIT}/g" \
        -e "s/{{INACTIVE_DAYS}}/${INACTIVE_DAYS}/g" \
        -e "s/{{INACTIVE_PLAYERS_LIMIT}}/${INACTIVE_PLAYERS_LIMIT}/g" \
        "${SQL_DIR}/diagnostics.sql" > "$tmp_sql"

    "$SQLITE3_EXE" "$tmp_db" < "$tmp_sql"

    rm -f "$tmp_db" "$tmp_sql"
    ok "Диагностика завершена"
}

run_maintenance() {
    print_header
    echo -e "${C_BOLD}Запуск обслуживания БД${C_RESET}"
    echo ""

    local selected=()
    for key in "${OPS_ORDER[@]}"; do
        if [ "${OPS_STATE[$key]}" = "true" ]; then
            selected+=("$key")
        fi
    done

    if [ ${#selected[@]} -eq 0 ]; then
        warn "Не выбрано ни одной операции"
        return 1
    fi

    echo -e "${C_YELLOW}Будут выполнены следующие операции:${C_RESET}"
    for key in "${selected[@]}"; do
        echo -e "  ${C_GREEN}✓${C_RESET} ${OPS_LABEL[$key]}"
    done
    echo ""

    echo -e "${C_RED}${C_BOLD}⚠  ВНИМАНИЕ: убедитесь, что у вас есть свежий ручной бэкап БД!${C_RESET}"
    echo -e "${C_RED}   Автоматический бэкап не заменяет ваши собственные резервные копии.${C_RESET}"
    echo ""

    if [ "$REQUIRE_CONFIRMATION" = "true" ]; then
        read -rp "Продолжить? [y/N]: " confirm
        if [ "$confirm" != "y" ] && [ "$confirm" != "Y" ]; then
            warn "Отменено пользователем"
            return 1
        fi
    fi

    if ! stop_server; then
        err "Не удалось остановить сервер"
        return 1
    fi

    LAST_BACKUP=""
    create_backup

    local size_before
    size_before=$(du -h "$DB_PATH" | cut -f1)
    log "Размер БД до: $size_before"

    local combined_sql="/tmp/conan_maint_$$.sql"
    : > "$combined_sql"
    for key in "${selected[@]}"; do
        local sql_file="${SQL_DIR}/${OPS_FILE[$key]}"
        if [ ! -f "$sql_file" ]; then
            warn "SQL-файл не найден: $sql_file (пропуск)"
            continue
        fi
        sed \
            -e "s/{{INACTIVE_DAYS}}/${INACTIVE_DAYS}/g" \
            -e "s/{{LARGE_BUILDING_PIECES}}/${LARGE_BUILDING_PIECES}/g" \
            "$sql_file" >> "$combined_sql"
        echo "" >> "$combined_sql"
    done

    log "Выполнение SQL-операций..."
    if "$SQLITE3_EXE" "$DB_PATH" < "$combined_sql"; then
        ok "Обслуживание завершено успешно"
    else
        err "Ошибка при обслуживании!"
        if [ -n "$LAST_BACKUP" ] && [ -f "$LAST_BACKUP" ]; then
            warn "Восстановление из бэкапа: $LAST_BACKUP"
            if [[ "$LAST_BACKUP" == *.gz ]]; then
                gunzip -c "$LAST_BACKUP" > "$DB_PATH"
            else
                cp "$LAST_BACKUP" "$DB_PATH"
            fi
            ok "БД восстановлена из бэкапа"
        fi
    fi

    rm -f "$combined_sql"

    local size_after
    size_after=$(du -h "$DB_PATH" | cut -f1)
    log "Размер БД после: $size_after"

    start_server
}

if [ ! -f "$DB_PATH" ]; then
    err "БД не найдена: $DB_PATH"
    err "Проверьте путь в $CONFIG_FILE"
    exit 1
fi

if ! command -v "$SQLITE3_EXE" >/dev/null 2>&1; then
    err "sqlite3 не найден ($SQLITE3_EXE). Установите: apt install sqlite3"
    exit 1
fi

main_menu
