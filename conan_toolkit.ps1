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

function Init-LogFile {
    if (-not $LogsEnabled) {
        return
    }
    if (-not (Test-Path $LogDir)) {
        New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
    }
    $ts = Get-Date -Format "yyyyMMdd_HHmmss"
    $script:CurrentLogFile = Join-Path $LogDir "conan_toolkit_$ts.log"
    @(
        "=== Conan Exiles DB Toolkit log ==="
        "Started: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
        "DB:      $DbPath"
        "Backups: $BackupDir"
        "==================================="
        ""
    ) | Set-Content -Path $script:CurrentLogFile -Encoding UTF8

    Get-ChildItem -Path $LogDir -Filter "conan_toolkit_*.log" -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$LogsRetentionDays) } |
        Remove-Item -Force -ErrorAction SilentlyContinue
}

function Log {
    param([string]$Message, [string]$Color = "White")
    $ts = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $line = "[$ts] $Message"
    Write-Host $line -ForegroundColor $Color
    if ($script:CurrentLogFile) {
        Add-Content -Path $script:CurrentLogFile -Value $line -ErrorAction SilentlyContinue
    }
}

function LogErr  { param([string]$m) Log "ERROR: $m" "Red" }
function LogWarn { param([string]$m) Log "WARN: $m" "Yellow" }
function LogOk   { param([string]$m) Log "OK: $m" "Green" }

if (-not (Test-Path $ConfigFile)) {
    LogErr "Config file not found: $ConfigFile"
    exit 1
}

$Cfg = Read-Ini -Path $ConfigFile

$DbPath      = Get-Cfg paths db_path
$BackupDir   = Get-Cfg paths backup_dir
$LogDir      = Get-Cfg paths log_dir "./logs"
$Sqlite3Exe  = Get-Cfg paths sqlite3_exe "sqlite3.exe"

$BackupEnabled  = (Get-Cfg backup enabled "true") -eq "true"
$BackupCompress = (Get-Cfg backup compress "true") -eq "true"
$RetentionDays  = [int](Get-Cfg backup retention_days 7)

$LogsEnabled        = (Get-Cfg logs enabled "true") -eq "true"
$LogsRetentionDays  = [int](Get-Cfg logs retention_days 30)
$CurrentLogFile     = $null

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
    Add-Op integrity_before  "Integrity check (before)"                  ((Get-Cfg operations integrity_check_before "true") -eq "true")           "01_integrity_before.sql"
    Add-Op pragmas           "Apply performance PRAGMAs"                 ((Get-Cfg operations apply_pragmas "true") -eq "true")                    "02_pragmas.sql"
    Add-Op stats_before      "DB stats (before)"                         $true                                                                     "03_stats_before.sql"
    Add-Op remove_bedrolls   "Remove bedrolls"                           ((Get-Cfg operations remove_bedrolls "true") -eq "true")                  "04_remove_bedrolls.sql"
    Add-Op remove_campfires  "Remove campfires"                          ((Get-Cfg operations remove_campfires "true") -eq "true")                 "05_remove_campfires.sql"
    Add-Op clean_orphaned    "Clean orphaned objects"                    ((Get-Cfg operations clean_orphaned_objects "true") -eq "true")           "06_clean_orphaned.sql"
    Add-Op remove_inactive   "Remove buildings of inactive players ($InactiveDays+ days)" ((Get-Cfg operations remove_inactive_player_buildings "false") -eq "true") "07_remove_inactive_buildings.sql"
    Add-Op remove_decay      "Remove buildings without owner (decay)"    ((Get-Cfg operations remove_decay_buildings "true") -eq "true")           "08_remove_decay.sql"
    Add-Op reindex           "REINDEX (rebuild indexes)"                 ((Get-Cfg operations reindex "true") -eq "true")                          "09_reindex.sql"
    Add-Op analyze           "ANALYZE (query planner statistics)"        ((Get-Cfg operations analyze "true") -eq "true")                          "10_analyze.sql"
    Add-Op vacuum            "VACUUM (defragment and shrink)"            ((Get-Cfg operations vacuum "true") -eq "true")                           "11_vacuum.sql"
    Add-Op stats_after       "DB stats (after)"                          $true                                                                     "12_stats_after.sql"
    Add-Op integrity_after   "Integrity check (after)"                   ((Get-Cfg operations integrity_check_after "true") -eq "true")            "13_integrity_after.sql"
}

function Print-Banner {
    Clear-Host
    Write-Host ""
    Write-Host "================================================================" -ForegroundColor Cyan
    Write-Host "    CONAN EXILES DB TOOLKIT" -ForegroundColor Cyan
    Write-Host "================================================================" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "DB:      $DbPath" -ForegroundColor DarkGray
    Write-Host "Backups: $BackupDir" -ForegroundColor DarkGray
    Write-Host ""
}

function Draw-MainMenu {
    param([int]$Cursor)
    Print-Banner
    Write-Host "Choose action:" -ForegroundColor White
    Write-Host ""
    $items = @(
        "Diagnostics",
        "DB maintenance",
        "Backup only",
        "Show config",
        "Exit"
    )
    for ($i = 0; $i -lt $items.Count; $i++) {
        if ($i -eq $Cursor) {
            Write-Host "  > $($items[$i])" -ForegroundColor Cyan
        } else {
            Write-Host "    $($items[$i])"
        }
    }
    Write-Host ""
    Write-Host "Up/Down navigate  Enter select  Q quit" -ForegroundColor DarkGray
}

function Main-Menu {
    $cursor = 0
    $itemsCount = 5
    [System.Console]::CursorVisible = $false
    try {
        while ($true) {
            Draw-MainMenu -Cursor $cursor
            $key = [System.Console]::ReadKey($true)
            switch ($key.Key) {
                "UpArrow"   { $cursor = ($cursor - 1 + $itemsCount) % $itemsCount }
                "DownArrow" { $cursor = ($cursor + 1) % $itemsCount }
                "Enter" {
                    [System.Console]::CursorVisible = $true
                    switch ($cursor) {
                        0 { Run-Diagnostics; Pause-Menu }
                        1 { Maintenance-Menu }
                        2 { Backup-Only; Pause-Menu }
                        3 { Show-Config; Pause-Menu }
                        4 { Clear-Host; Write-Host "Bye."; return }
                    }
                    [System.Console]::CursorVisible = $false
                }
                "Escape" { Clear-Host; Write-Host "Bye."; return }
                "Q"      { Clear-Host; Write-Host "Bye."; return }
            }
        }
    } finally {
        [System.Console]::CursorVisible = $true
    }
}

function Draw-MaintenanceMenu {
    param([int]$Cursor)
    Print-Banner
    Write-Host "Choose operations to run:" -ForegroundColor White
    Write-Host ""
    for ($i = 0; $i -lt $Operations.Count; $i++) {
        $op = $Operations[$i]
        $isCursor = ($i -eq $Cursor)

        if ($isCursor) {
            Write-Host "  " -NoNewline
            Write-Host "> " -ForegroundColor Cyan -NoNewline
        } else {
            Write-Host "    " -NoNewline
        }

        if ($op.State) {
            Write-Host "[" -NoNewline
            Write-Host "x" -ForegroundColor Green -NoNewline
            Write-Host "] " -NoNewline
        } else {
            Write-Host "[ ] " -NoNewline
        }

        if ($isCursor) {
            Write-Host $op.Label -ForegroundColor Cyan
        } else {
            Write-Host $op.Label
        }
    }
    Write-Host ""
    Write-Host "Up/Down navigate  SPACE toggle  A select all  S deselect all" -ForegroundColor DarkGray
    Write-Host "D defaults  ENTER run  Q back" -ForegroundColor DarkGray
}

function Maintenance-Menu {
    Load-Operations
    $cursor = 0
    [System.Console]::CursorVisible = $false
    try {
        while ($true) {
            Draw-MaintenanceMenu -Cursor $cursor
            $key = [System.Console]::ReadKey($true)
            switch ($key.Key) {
                "UpArrow"   { $cursor = ($cursor - 1 + $Operations.Count) % $Operations.Count }
                "DownArrow" { $cursor = ($cursor + 1) % $Operations.Count }
                "Spacebar"  { $Operations[$cursor].State = -not $Operations[$cursor].State }
                "A"         { foreach ($op in $Operations) { $op.State = $true } }
                "S"         { foreach ($op in $Operations) { $op.State = $false } }
                "D"         { Load-Operations }
                "Enter" {
                    [System.Console]::CursorVisible = $true
                    Run-Maintenance
                    Pause-Menu
                    Load-Operations
                    [System.Console]::CursorVisible = $false
                }
                "Escape" { return }
                "Q"      { return }
            }
        }
    } finally {
        [System.Console]::CursorVisible = $true
    }
}

function Pause-Menu {
    Write-Host ""
    Write-Host "Press any key to continue..." -ForegroundColor DarkGray
    [System.Console]::ReadKey($true) | Out-Null
}

function Show-Config {
    Print-Banner
    Write-Host "Current config: $ConfigFile" -ForegroundColor White
    Write-Host ""
    Get-Content $ConfigFile
}

function Test-DbLocked {
    try {
        $stream = [System.IO.File]::Open($DbPath, "Open", "ReadWrite", "None")
        $stream.Close()
        return $false
    } catch {
        return $true
    }
}

function Ensure-DbUnlocked {
    if (Test-DbLocked) {
        LogErr "DB is locked - another process is using the file"
        LogErr "Stop the server/game and try again"
        return $false
    }
    return $true
}

function Create-Backup {
    if (-not $BackupEnabled) {
        LogWarn "Backup disabled in config"
        return $null
    }
    if (-not (Test-Path $BackupDir)) {
        New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
    }
    $ts = Get-Date -Format "yyyyMMdd_HHmmss"
    $dbName = Split-Path $DbPath -Leaf
    $backupFile = Join-Path $BackupDir "$dbName.$ts.bak"
    Log "Creating backup: $backupFile"
    Copy-Item -Path $DbPath -Destination $backupFile

    if ($BackupCompress) {
        Compress-Archive -Path $backupFile -DestinationPath "$backupFile.zip" -Force
        Remove-Item $backupFile
        $backupFile = "$backupFile.zip"
        LogOk "Backup compressed: $backupFile"
    } else {
        LogOk "Backup created: $backupFile"
    }

    Get-ChildItem -Path $BackupDir -Filter "$dbName.*.bak*" |
        Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$RetentionDays) } |
        Remove-Item -Force
    Log "Old backups (>$RetentionDays days) removed"
    return $backupFile
}

function Backup-Only {
    Init-LogFile
    Print-Banner
    Write-Host "Creating backup" -ForegroundColor White
    Write-Host ""
    if (-not (Ensure-DbUnlocked)) {
        return
    }
    Create-Backup | Out-Null
    if ($script:CurrentLogFile) { Log "Log saved: $script:CurrentLogFile" }
}

function Run-Diagnostics {
    Init-LogFile
    Print-Banner
    Write-Host "Running diagnostics" -ForegroundColor White
    Write-Host ""

    if (-not (Test-Path $DbPath)) {
        LogErr "DB not found: $DbPath"
        return
    }

    $tmpDb = Join-Path $env:TEMP "conan_diag_$PID.db"
    $tmpSql = Join-Path $env:TEMP "conan_diag_$PID.sql"

    Log "Copying DB for safe diagnostics..."
    Copy-Item -Path $DbPath -Destination $tmpDb -Force

    $sql = Get-Content (Join-Path $SqlDir "diagnostics.sql") -Raw
    $sql = $sql -replace '\{\{TOP_BUILDERS_LIMIT\}\}', $TopBuildersLimit
    $sql = $sql -replace '\{\{LARGE_BUILDING_PIECES\}\}', $LargeBuildingPieces
    $sql = $sql -replace '\{\{LARGE_BUILDINGS_LIMIT\}\}', $LargeBuildingsLimit
    $sql = $sql -replace '\{\{INACTIVE_DAYS\}\}', $InactiveDays
    $sql = $sql -replace '\{\{INACTIVE_PLAYERS_LIMIT\}\}', $InactivePlayersLimit
    Set-Content -Path $tmpSql -Value $sql

    $output = Get-Content $tmpSql | & $Sqlite3Exe $tmpDb
    $output | ForEach-Object {
        Write-Host $_
        if ($script:CurrentLogFile) {
            Add-Content -Path $script:CurrentLogFile -Value $_ -ErrorAction SilentlyContinue
        }
    }

    Remove-Item $tmpDb, $tmpSql -ErrorAction SilentlyContinue
    LogOk "Diagnostics done"
    if ($script:CurrentLogFile) { Log "Log saved: $script:CurrentLogFile" }
}

function Run-Maintenance {
    Init-LogFile
    Print-Banner
    Write-Host "Running DB maintenance" -ForegroundColor White
    Write-Host ""

    $selected = $Operations | Where-Object { $_.State }
    if ($selected.Count -eq 0) {
        LogWarn "No operations selected"
        return
    }

    Write-Host "The following operations will run:" -ForegroundColor Yellow
    foreach ($op in $selected) {
        Write-Host "  x $($op.Label)" -ForegroundColor Green
    }
    Write-Host ""

    Write-Host "WARNING - Before running:" -ForegroundColor Red
    Write-Host "  1. Stop the server or close the game" -ForegroundColor Red
    Write-Host "  2. Make a manual backup of the DB" -ForegroundColor Red
    Write-Host ""

    if ($RequireConfirmation) {
        $confirm = Read-Host "Server stopped and backup made? Continue? [y/N]"
        if ($confirm -ne "y" -and $confirm -ne "Y") {
            LogWarn "Cancelled by user"
            return
        }
    }

    if (-not (Ensure-DbUnlocked)) {
        return
    }

    $backupFile = Create-Backup

    $sizeBefore = (Get-Item $DbPath).Length / 1MB
    Log ("DB size before: {0:N2} MB" -f $sizeBefore)

    $combinedSql = Join-Path $env:TEMP "conan_maint_$PID.sql"
    "" | Set-Content $combinedSql

    foreach ($op in $selected) {
        $sqlFile = Join-Path $SqlDir $op.File
        if (-not (Test-Path $sqlFile)) {
            LogWarn "SQL file not found: $sqlFile (skip)"
            continue
        }
        $content = Get-Content $sqlFile -Raw
        $content = $content -replace '\{\{INACTIVE_DAYS\}\}', $InactiveDays
        $content = $content -replace '\{\{LARGE_BUILDING_PIECES\}\}', $LargeBuildingPieces
        Add-Content -Path $combinedSql -Value $content
        Add-Content -Path $combinedSql -Value ""
    }

    Log "Running SQL operations..."
    $success = $false
    try {
        $output = Get-Content $combinedSql | & $Sqlite3Exe $DbPath
        $output | ForEach-Object {
            Write-Host $_
            if ($script:CurrentLogFile) {
                Add-Content -Path $script:CurrentLogFile -Value $_ -ErrorAction SilentlyContinue
            }
        }
        if ($LASTEXITCODE -eq 0) {
            $success = $true
            LogOk "Maintenance completed successfully"
        } else {
            LogErr "sqlite3 returned exit code $LASTEXITCODE"
        }
    } catch {
        LogErr "Error: $_"
    }

    if (-not $success -and $backupFile -and (Test-Path $backupFile)) {
        LogWarn "Restoring from backup: $backupFile"
        if ($backupFile.EndsWith(".zip")) {
            Expand-Archive -Path $backupFile -DestinationPath $BackupDir -Force
            $extractedName = (Split-Path $backupFile -Leaf) -replace '\.zip$',''
            $extracted = Join-Path $BackupDir $extractedName
            Copy-Item -Path $extracted -Destination $DbPath -Force
            Remove-Item $extracted
        } else {
            Copy-Item -Path $backupFile -Destination $DbPath -Force
        }
        LogOk "DB restored from backup"
    }

    Remove-Item $combinedSql -ErrorAction SilentlyContinue

    $sizeAfter = (Get-Item $DbPath).Length / 1MB
    Log ("DB size after: {0:N2} MB" -f $sizeAfter)

    if ($script:CurrentLogFile) { Log "Log saved: $script:CurrentLogFile" }

    Write-Host ""
    Write-Host "Done." -ForegroundColor Green -NoNewline
    Write-Host " You can start the server/game now." -ForegroundColor DarkGray
}

if (-not (Test-Path $DbPath)) {
    LogErr "DB not found: $DbPath"
    LogErr "Check the path in $ConfigFile"
    exit 1
}

Main-Menu
