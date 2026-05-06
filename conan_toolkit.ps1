$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$ConfigFile = Join-Path $ScriptDir "conan_toolkit.ini"
$SqlDir = Join-Path $ScriptDir "sql"

function Read-Ini {
    param([string]$Path)
    $ini = @{}
    $section = ""
    Get-Content $Path | ForEach-Object {
        $line = $_.Trim()
        if ($line -eq "" -or $line.StartsWith("#") -or $line.StartsWith(";")) { return }
        if ($line -match '^\[(.+)\]$') {
            $section = $Matches[1]
            $ini[$section] = @{}
        } elseif ($line -match '^([^=]+)=(.*)$') {
            $key = $Matches[1].Trim()
            $value = $Matches[2].Trim()
            $ini[$section][$key] = $value
        }
    }
    return $ini
}

function Get-Cfg {
    param([string]$Section, [string]$Key, $Default = $null)
    if ($Cfg.ContainsKey($Section) -and $Cfg[$Section].ContainsKey($Key)) {
        return $Cfg[$Section][$Key]
    }
    return $Default
}

function Log {
    param([string]$Message, [string]$Color = "White")
    $ts = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    Write-Host "[$ts] $Message" -ForegroundColor $Color
}

function LogErr  { param([string]$m) Log "ОШИБКА: $m" "Red" }
function LogWarn { param([string]$m) Log "ВНИМАНИЕ: $m" "Yellow" }
function LogOk   { param([string]$m) Log "OK: $m" "Green" }

if (-not (Test-Path $ConfigFile)) {
    LogErr "Конфигурационный файл не найден: $ConfigFile"
    exit 1
}

$Cfg = Read-Ini -Path $ConfigFile

$ServerDir   = Get-Cfg paths server_dir
$DbPath      = Get-Cfg paths db_path
$BackupDir   = Get-Cfg paths backup_dir
$Sqlite3Exe  = Get-Cfg paths sqlite3_exe "sqlite3.exe"

$ServiceName = Get-Cfg service service_name
$ServiceType = Get-Cfg service service_type "service"
$ProcessName = Get-Cfg service process_name "ConanSandboxServer"

$BackupEnabled  = (Get-Cfg backup enabled "true") -eq "true"
$BackupCompress = (Get-Cfg backup compress "true") -eq "true"
$RetentionDays  = [int](Get-Cfg backup retention_days 7)

$InactiveDays         = [int](Get-Cfg criteria inactive_player_days 30)
$LargeBuildingPieces  = [int](Get-Cfg criteria large_building_pieces 1000)

$TopBuildersLimit     = [int](Get-Cfg diagnostics top_builders_limit 20)
$LargeBuildingsLimit  = [int](Get-Cfg diagnostics large_buildings_limit 30)
$InactivePlayersLimit = [int](Get-Cfg diagnostics inactive_players_limit 30)

$RequireConfirmation = (Get-Cfg behavior require_confirmation "true") -eq "true"

$Operations = [System.Collections.Generic.List[object]]::new()

function Add-Op {
    param([string]$Key, [string]$Label, [bool]$State, [string]$File)
    $Operations.Add([PSCustomObject]@{
        Key = $Key; Label = $Label; State = $State; File = $File
    })
}

function Load-Operations {
    $Operations.Clear()
    Add-Op integrity_before  "Проверка целостности БД (до)"           ((Get-Cfg operations integrity_check_before "true") -eq "true")           "01_integrity_before.sql"
    Add-Op pragmas           "Применение PRAGMA для производительности" ((Get-Cfg operations apply_pragmas "true") -eq "true")                  "02_pragmas.sql"
    Add-Op stats_before      "Статистика БД (до)"                     $true                                                                     "03_stats_before.sql"
    Add-Op remove_bedrolls   "Удаление спальников"                    ((Get-Cfg operations remove_bedrolls "true") -eq "true")                  "04_remove_bedrolls.sql"
    Add-Op remove_campfires  "Удаление костров"                       ((Get-Cfg operations remove_campfires "true") -eq "true")                 "05_remove_campfires.sql"
    Add-Op clean_orphaned    "Очистка осиротевших объектов"           ((Get-Cfg operations clean_orphaned_objects "true") -eq "true")           "06_clean_orphaned.sql"
    Add-Op remove_inactive   "Удаление построек неактивных игроков ($InactiveDays+ дней)" ((Get-Cfg operations remove_inactive_player_buildings "false") -eq "true") "07_remove_inactive_buildings.sql"
    Add-Op remove_decay      "Удаление построек без владельца (decay)" ((Get-Cfg operations remove_decay_buildings "true") -eq "true")          "08_remove_decay.sql"
    Add-Op reindex           "REINDEX (перестроение индексов)"        ((Get-Cfg operations reindex "true") -eq "true")                          "09_reindex.sql"
    Add-Op analyze           "ANALYZE (статистика для query planner)" ((Get-Cfg operations analyze "true") -eq "true")                          "10_analyze.sql"
    Add-Op vacuum            "VACUUM (дефрагментация и сжатие)"       ((Get-Cfg operations vacuum "true") -eq "true")                           "11_vacuum.sql"
    Add-Op stats_after       "Статистика БД (после)"                  $true                                                                     "12_stats_after.sql"
    Add-Op integrity_after   "Проверка целостности БД (после)"        ((Get-Cfg operations integrity_check_after "true") -eq "true")            "13_integrity_after.sql"
}

function Print-Header {
    Clear-Host
    Write-Host ""
    Write-Host "════════════════════════════════════════════════════════════════" -ForegroundColor Cyan
    Write-Host "    🗡️  CONAN EXILES DB TOOLKIT — главное меню" -ForegroundColor Cyan
    Write-Host "════════════════════════════════════════════════════════════════" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "БД:     $DbPath"
    Write-Host "Сервис: $ServiceName ($ServiceType)"
    Write-Host "Бэкапы: $BackupDir (хранение: $RetentionDays дней)"
    Write-Host ""
}

function Pause-Menu {
    Write-Host ""
    Read-Host "Нажмите Enter для продолжения"
}

function Show-Config {
    Print-Header
    Write-Host "Текущая конфигурация ($ConfigFile):" -ForegroundColor White
    Write-Host ""
    Get-Content $ConfigFile
}

function Stop-Server {
    Log "Остановка сервера..."
    try {
        if ($ServiceType -eq "service") {
            Stop-Service -Name $ServiceName -Force -ErrorAction Stop
            Start-Sleep -Seconds 5
        } elseif ($ServiceType -eq "process") {
            Get-Process -Name $ProcessName -ErrorAction SilentlyContinue | Stop-Process -Force
            Start-Sleep -Seconds 5
        }
    } catch {
        LogWarn "Не удалось остановить через службу. Попытка завершить процесс..."
        Get-Process -Name $ProcessName -ErrorAction SilentlyContinue | Stop-Process -Force
        Start-Sleep -Seconds 5
    }

    for ($i = 1; $i -le 30; $i++) {
        try {
            $stream = [System.IO.File]::Open($DbPath, "Open", "Read", "None")
            $stream.Close()
            return $true
        } catch {
            Log "БД заблокирована, ожидание... ($i/30)"
            Start-Sleep -Seconds 2
        }
    }
    LogErr "БД остаётся заблокированной"
    return $false
}

function Start-Server {
    Log "Запуск сервера..."
    try {
        if ($ServiceType -eq "service") {
            Start-Service -Name $ServiceName -ErrorAction Stop
            LogOk "Сервер запущен"
        } else {
            LogWarn "Тип сервиса '$ServiceType' — запустите вручную"
        }
    } catch {
        LogWarn "Запуск не удался: $_"
    }
}

function Create-Backup {
    if (-not $BackupEnabled) {
        LogWarn "Бэкап отключён в конфигурации"
        return $null
    }
    if (-not (Test-Path $BackupDir)) {
        New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
    }
    $ts = Get-Date -Format "yyyyMMdd_HHmmss"
    $dbName = Split-Path $DbPath -Leaf
    $backupFile = Join-Path $BackupDir "$dbName.$ts.bak"
    Log "Создание резервной копии: $backupFile"
    Copy-Item -Path $DbPath -Destination $backupFile

    if ($BackupCompress) {
        Compress-Archive -Path $backupFile -DestinationPath "$backupFile.zip" -Force
        Remove-Item $backupFile
        $backupFile = "$backupFile.zip"
        LogOk "Бэкап сжат: $backupFile"
    } else {
        LogOk "Бэкап создан: $backupFile"
    }

    Get-ChildItem -Path $BackupDir -Filter "$dbName.*.bak*" |
        Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$RetentionDays) } |
        Remove-Item -Force
    Log "Старые бэкапы (>$RetentionDays дней) удалены"
    return $backupFile
}

function Backup-Only {
    Print-Header
    Write-Host "Создание резервной копии" -ForegroundColor White
    Write-Host ""
    if (-not (Stop-Server)) {
        LogErr "Не удалось остановить сервер"
        return
    }
    Create-Backup | Out-Null
    Start-Server
}

function Run-Diagnostics {
    Print-Header
    Write-Host "Запуск диагностики" -ForegroundColor White
    Write-Host ""

    if (-not (Test-Path $DbPath)) {
        LogErr "БД не найдена: $DbPath"
        return
    }

    $tmpDb = Join-Path $env:TEMP "conan_diag_$PID.db"
    $tmpSql = Join-Path $env:TEMP "conan_diag_$PID.sql"

    Log "Копирование БД для безопасной диагностики..."
    Copy-Item -Path $DbPath -Destination $tmpDb -Force

    $sql = Get-Content (Join-Path $SqlDir "diagnostics.sql") -Raw
    $sql = $sql -replace '\{\{TOP_BUILDERS_LIMIT\}\}', $TopBuildersLimit
    $sql = $sql -replace '\{\{LARGE_BUILDING_PIECES\}\}', $LargeBuildingPieces
    $sql = $sql -replace '\{\{LARGE_BUILDINGS_LIMIT\}\}', $LargeBuildingsLimit
    $sql = $sql -replace '\{\{INACTIVE_DAYS\}\}', $InactiveDays
    $sql = $sql -replace '\{\{INACTIVE_PLAYERS_LIMIT\}\}', $InactivePlayersLimit
    Set-Content -Path $tmpSql -Value $sql

    Get-Content $tmpSql | & $Sqlite3Exe $tmpDb

    Remove-Item $tmpDb, $tmpSql -ErrorAction SilentlyContinue
    LogOk "Диагностика завершена"
}

function Run-Maintenance {
    Print-Header
    Write-Host "Запуск обслуживания БД" -ForegroundColor White
    Write-Host ""

    $selected = $Operations | Where-Object { $_.State }
    if ($selected.Count -eq 0) {
        LogWarn "Не выбрано ни одной операции"
        return
    }

    Write-Host "Будут выполнены следующие операции:" -ForegroundColor Yellow
    foreach ($op in $selected) {
        Write-Host "  ✓ $($op.Label)" -ForegroundColor Green
    }
    Write-Host ""

    Write-Host "⚠  ВНИМАНИЕ: убедитесь, что у вас есть свежий ручной бэкап БД!" -ForegroundColor Red
    Write-Host "   Автоматический бэкап не заменяет ваши собственные резервные копии." -ForegroundColor Red
    Write-Host ""

    if ($RequireConfirmation) {
        $confirm = Read-Host "Продолжить? [y/N]"
        if ($confirm -ne "y" -and $confirm -ne "Y") {
            LogWarn "Отменено пользователем"
            return
        }
    }

    if (-not (Stop-Server)) {
        LogErr "Не удалось остановить сервер"
        return
    }

    $backupFile = Create-Backup

    $sizeBefore = (Get-Item $DbPath).Length / 1MB
    Log ("Размер БД до: {0:N2} МБ" -f $sizeBefore)

    $combinedSql = Join-Path $env:TEMP "conan_maint_$PID.sql"
    "" | Set-Content $combinedSql

    foreach ($op in $selected) {
        $sqlFile = Join-Path $SqlDir $op.File
        if (-not (Test-Path $sqlFile)) {
            LogWarn "SQL-файл не найден: $sqlFile (пропуск)"
            continue
        }
        $content = Get-Content $sqlFile -Raw
        $content = $content -replace '\{\{INACTIVE_DAYS\}\}', $InactiveDays
        $content = $content -replace '\{\{LARGE_BUILDING_PIECES\}\}', $LargeBuildingPieces
        Add-Content -Path $combinedSql -Value $content
        Add-Content -Path $combinedSql -Value ""
    }

    Log "Выполнение SQL-операций..."
    $success = $false
    try {
        Get-Content $combinedSql | & $Sqlite3Exe $DbPath
        if ($LASTEXITCODE -eq 0) {
            $success = $true
            LogOk "Обслуживание завершено успешно"
        } else {
            LogErr "sqlite3 вернул код $LASTEXITCODE"
        }
    } catch {
        LogErr "Ошибка: $_"
    }

    if (-not $success -and $backupFile -and (Test-Path $backupFile)) {
        LogWarn "Восстановление из бэкапа: $backupFile"
        if ($backupFile.EndsWith(".zip")) {
            Expand-Archive -Path $backupFile -DestinationPath $BackupDir -Force
            $extractedName = (Split-Path $backupFile -Leaf) -replace '\.zip$',''
            $extracted = Join-Path $BackupDir $extractedName
            Copy-Item -Path $extracted -Destination $DbPath -Force
            Remove-Item $extracted
        } else {
            Copy-Item -Path $backupFile -Destination $DbPath -Force
        }
        LogOk "БД восстановлена из бэкапа"
    }

    Remove-Item $combinedSql -ErrorAction SilentlyContinue

    $sizeAfter = (Get-Item $DbPath).Length / 1MB
    Log ("Размер БД после: {0:N2} МБ" -f $sizeAfter)

    Start-Server
}

function Maintenance-Menu {
    Load-Operations
    while ($true) {
        Print-Header
        Write-Host "Выберите операции для выполнения:" -ForegroundColor White
        Write-Host ""
        for ($i = 0; $i -lt $Operations.Count; $i++) {
            $op = $Operations[$i]
            if ($op.State) {
                Write-Host ("  {0,2}) [✓] {1}" -f ($i+1), $op.Label) -ForegroundColor Green
            } else {
                Write-Host ("  {0,2}) [ ] {1}" -f ($i+1), $op.Label)
            }
        }
        Write-Host ""
        Write-Host "  a) Выбрать всё            n) Снять все галочки" -ForegroundColor Cyan
        Write-Host "  d) Сбросить к дефолту     s) Запустить обслуживание" -ForegroundColor Cyan
        Write-Host "  b) Назад в главное меню" -ForegroundColor Cyan
        Write-Host ""
        $cmd = Read-Host "Команда (номер для переключения / a / n / d / s / b)"

        switch ($cmd) {
            "a" { foreach ($op in $Operations) { $op.State = $true } }
            "n" { foreach ($op in $Operations) { $op.State = $false } }
            "d" { Load-Operations }
            "s" { Run-Maintenance; Pause-Menu; Load-Operations }
            "b" { return }
            default {
                if ($cmd -match '^\d+$') {
                    $idx = [int]$cmd - 1
                    if ($idx -ge 0 -and $idx -lt $Operations.Count) {
                        $Operations[$idx].State = -not $Operations[$idx].State
                    } else {
                        LogWarn "Номер вне диапазона"
                        Start-Sleep -Seconds 1
                    }
                } else {
                    LogWarn "Неверная команда"
                    Start-Sleep -Seconds 1
                }
            }
        }
    }
}

function Main-Menu {
    while ($true) {
        Print-Header
        Write-Host "Выберите действие:" -ForegroundColor White
        Write-Host ""
        Write-Host "  1) 🔍 Диагностика (без остановки сервера)"
        Write-Host "  2) 🧹 Обслуживание БД (с меню выбора операций)"
        Write-Host "  3) 💾 Только создать бэкап"
        Write-Host "  4) ⚙️  Показать текущую конфигурацию"
        Write-Host "  5) 🚪 Выход"
        Write-Host ""
        $choice = Read-Host "Ваш выбор [1-5]"

        switch ($choice) {
            "1" { Run-Diagnostics; Pause-Menu }
            "2" { Maintenance-Menu }
            "3" { Backup-Only; Pause-Menu }
            "4" { Show-Config; Pause-Menu }
            "5" { Write-Host "Выход."; exit 0 }
            default { LogWarn "Неверный выбор"; Start-Sleep -Seconds 1 }
        }
    }
}

if (-not (Test-Path $DbPath)) {
    LogErr "БД не найдена: $DbPath"
    LogErr "Проверьте путь в $ConfigFile"
    exit 1
}

Main-Menu
