<div align="center">

# 🗡️ conan-exiles-db-toolkit

**Скрипты обслуживания SQLite для Conan Exiles Enhanced (UE5)**

Интерактивное меню, диагностика, очистка, оптимизация и автобэкапы.
Работает с любым сервером — арендованным, локальным или Co-op.

[![SQLite](https://img.shields.io/badge/SQLite-3-003B57?logo=sqlite&logoColor=white)](https://sqlite.org/)
[![Bash](https://img.shields.io/badge/Bash-4EAA25?logo=gnu-bash&logoColor=white)](#)
[![PowerShell](https://img.shields.io/badge/PowerShell-5391FE?logo=powershell&logoColor=white)](#)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](#)

</div>

---

> [!CAUTION]
> ## ⚠️ ВСЕГДА ДЕЛАЙТЕ РЕЗЕРВНУЮ КОПИЮ БД ВРУЧНУЮ
>
> Скрипт автоматически создаёт бэкап перед обслуживанием, но **НЕ полагайтесь только на него**. Перед первым запуском, перед любыми изменениями и регулярно — копируйте `game_0.db` в безопасное место **самостоятельно**.

---

## 📖 Что это

Conan Exiles использует SQLite для сохранения мира. Funcom не настраивает БД под нагрузку — все параметры остаются дефолтными. После 30+ игроков, больших построек или обновления **Enhanced (UE5)** БД становится главным источником лагов.

Этот тулкит делает одно: **обслуживает файл `game_0.db`**.

- 🔍 Диагностика — кто из игроков топит сервер постройками
- 🧹 Очистка — спальники, костры, осиротевшие объекты, заброшенные постройки
- ⚡ Оптимизация — PRAGMA, REINDEX, ANALYZE, VACUUM
- 💾 Автобэкап с ротацией и автовосстановлением при ошибках
- 📝 Логи каждого запуска сохраняются в папку `logs/` с автоудалением старых

**Что тулкит НЕ делает:** не запускает и не останавливает сервер. Это вы делаете сами — как удобно.

---

## 🚀 Как пользоваться

Workflow одинаковый для всех:

1. **Остановите сервер** (или закройте игру для Co-op)
2. **Получите доступ к `game_0.db`** (см. ниже для вашего сценария)
3. **Запустите тулкит**, выберите операции, нажмите Enter
4. **Запустите сервер обратно**

---

## 📦 Установка

```bash
git clone https://github.com/MrCerber/conan-exiles-db-toolkit.git
cd conan-exiles-db-toolkit
```

Или скачайте ZIP: **Code → Download ZIP** на странице репозитория.

## 📋 Установка SQLite

Тулкит требует утилиту `sqlite3` для работы с БД.

### 🐧 Linux

```bash
sudo apt install sqlite3
```

После установки `sqlite3` доступен глобально — больше ничего настраивать не нужно.

Проверьте, что работает:

```bash
sqlite3 --version
```

### 🪟 Windows

1. Перейдите на [sqlite.org/download.html](https://sqlite.org/download.html)
2. В разделе **"Precompiled Binaries for Windows"** скачайте `sqlite-tools-win-x64-XXXXXXX.zip`
3. Распакуйте архив. Внутри будет несколько `.exe`-файлов — нужен только **`sqlite3.exe`**
4. Положите `sqlite3.exe` в любое удобное место, например `C:\Tools\sqlite3.exe`

> [!TIP]
> Распаковщик может создать вложенную папку (например `C:\Tools\sqlite-tools-win-x64-XXX\sqlite3.exe`). Это нормально — главное запомните полный путь до `sqlite3.exe`.

После этого нужно сделать **одно из двух:**

#### Вариант 1: Указать полный путь в `conan_toolkit.ini` (проще)

Откройте `conan_toolkit.ini` и измените строку:

```ini
sqlite3_exe = C:\Tools\sqlite3.exe
```

(укажите свой реальный путь к `sqlite3.exe`)

Готово. Можно запускать тулкит.

#### Вариант 2: Добавить sqlite3 в PATH (один раз — работает везде)

Этот вариант удобнее, если планируете пользоваться `sqlite3` из любой папки в будущем.

1. Нажмите `Win` → введите "Environment Variables" → откройте **"Edit the system environment variables"**
2. Кнопка **Environment Variables**
3. В разделе **"User variables"** найдите `Path` → нажмите **Edit** → **New**
4. Добавьте папку, в которой лежит `sqlite3.exe` (например `C:\Tools` — **папку, не сам exe**)
5. **OK** → **OK** → **OK**
6. Закройте все открытые окна PowerShell и откройте новое — PATH обновится только в новых окнах

В `conan_toolkit.ini` оставьте дефолтное:

```ini
sqlite3_exe = sqlite3
```

Проверьте, что работает (в новом окне PowerShell):

```powershell
sqlite3 --version
```

Если выдало версию (`3.XX.X 2026-XX-XX ...`) — всё готово.

---

## 🎯 Сценарии использования

### 🏠 Локальный сервер (PC, VPS, Docker, systemd, LGSM, любой Linux/Windows)

`game_0.db` находится прямо на машине:

```
.../ConanSandbox/Saved/game_0.db
```

В `conan_toolkit.ini` укажите путь:

```ini
[paths]
db_path = /home/steam/conan-server/ConanSandbox/Saved/game_0.db
backup_dir = /home/steam/conan-backups
```

Остановите сервер привычным способом → запустите тулкит → запустите сервер обратно.

### 🌐 Арендованный сервер (GPORTAL, Nitrado, Host Havoc, и др.)

У вас нет доступа к командной строке сервера. Workflow:

1. Остановите сервер через панель управления хостинга
2. Скачайте `game_0.db` через FTP/SFTP к себе на компьютер
3. Положите файл в папку с тулкитом (или укажите путь в `conan_toolkit.ini`)
4. Запустите тулкит локально, обработайте файл
5. Загрузите обработанный `game_0.db` обратно на сервер
6. Запустите сервер через панель

```ini
[paths]
db_path = ./game_0.db
backup_dir = ./backups
```

### 🎮 Co-op (Singleplayer/Co-op в обычной игре)

Файл находится в папке установки игры через Steam:

```
...\Steam\steamapps\common\Conan Exiles\ConanSandbox\Saved\game_0.db
```

> [!TIP]
> Самый быстрый способ найти: Steam → правый клик на Conan Exiles → **Manage → Browse local files** → перейдите в `ConanSandbox\Saved\`.

В `conan_toolkit.ini`:

```ini
[paths]
db_path = C:\Program Files (x86)\Steam\steamapps\common\Conan Exiles\ConanSandbox\Saved\game_0.db
backup_dir = C:\ConanBackups
sqlite3_exe = C:\Tools\sqlite3.exe
```

**Закройте игру** через меню → запустите тулкит → откройте игру обратно.

---

## ▶️ Запуск

### Linux

```bash
chmod +x conan_toolkit.sh
./conan_toolkit.sh
```

### Windows

> [!IMPORTANT]
> **Каждый раз** при скачивании или обновлении файлов с GitHub нужно снимать блокировку через `Unblock-File`. Windows автоматически блокирует все файлы из интернета, и без `Unblock-File` PowerShell откажется их запускать.

В PowerShell:

```powershell
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser    # один раз на компьютере
Unblock-File -Path .\conan_toolkit.ps1                                  # после каждого скачивания
.\conan_toolkit.ps1                                                     # запуск
```

Если обновили скрипт через **Code → Download ZIP** — выполните `Unblock-File` снова.

При установке через `git clone`/`git pull` файлы **не блокируются** — `Unblock-File` тогда не нужен.

---

## 📋 Интерфейс

### Главное меню

```
================================================================
    CONAN EXILES DB TOOLKIT
================================================================

DB:      /path/to/game_0.db
Backups: /path/to/backups

Choose action:

  > Diagnostics
    DB maintenance
    Backup only
    Show config
    Exit

Up/Down navigate  Enter select  Q quit
```

### Меню обслуживания (чекбоксы)

```
Choose operations to run:

  > [x] Integrity check (before)
    [x] Apply performance PRAGMAs
    [x] DB stats (before)
    [x] Remove bedrolls
    [x] Remove campfires
    [x] Clean orphaned objects
    [ ] Remove buildings of inactive players (30+ days)
    [x] Remove buildings without owner (decay)
    [x] REINDEX (rebuild indexes)
    [x] ANALYZE (query planner statistics)
    [x] VACUUM (defragment and shrink)
    [x] DB stats (after)
    [x] Integrity check (after)

Up/Down navigate  SPACE toggle  A select all  S deselect all
D defaults  ENTER run  Q back
```

> [!NOTE]
> Текст меню и логи скрипта — на английском, чтобы избежать проблем с кодировкой на Windows. Документация (этот README) — на русском.

| Клавиша | Действие |
| --- | --- |
| `↑` `↓` | Навигация |
| `SPACE` | Отметить / снять выбор |
| `A` | Выбрать всё |
| `S` | Снять все галочки |
| `D` | Сбросить к значениям из INI |
| `ENTER` | Запустить выбранные операции |
| `Q` `Esc` | Назад |

---

## 🔧 Список операций

| # | Операция | Безопасность |
|---|----------|--------------|
| 1 | Integrity check (до) | ✅ Read-only |
| 2 | PRAGMAs (`synchronous=NORMAL`, `WAL`, `cache=64MB`, `mmap=256MB`) | ✅ Безопасно |
| 3 | Stats (до) | ✅ Read-only |
| 4 | Удаление спальников | ⚠️ Изменяет БД |
| 5 | Удаление костров | ⚠️ Изменяет БД |
| 6 | Очистка осиротевших объектов | ⚠️ Изменяет БД |
| 7 | Удаление построек неактивных игроков (30+ дней) | 🚨 **Удаляет данные** |
| 8 | Удаление построек без владельца (decay) | 🚨 **Удаляет данные** |
| 9 | REINDEX | ✅ Безопасно |
| 10 | ANALYZE | ✅ Безопасно |
| 11 | VACUUM | ✅ Безопасно |
| 12 | Stats (после) | ✅ Read-only |
| 13 | Integrity check (после) | ✅ Read-only |

> [!WARNING]
> Операции **7** и **8** удаляют данные игроков. По умолчанию операция 7 выключена. Включайте только если понимаете последствия и есть свежий бэкап.

---

## ⚙️ Конфигурация (`conan_toolkit.ini`)

```ini
[paths]
db_path = ./game_0.db
backup_dir = ./backups
log_dir = ./logs
sqlite3_exe = sqlite3

[backup]
enabled = true
compress = true
retention_days = 7

[logs]
enabled = true
retention_days = 30

[criteria]
inactive_player_days = 30
large_building_pieces = 1000

[operations]
remove_bedrolls = true
remove_campfires = true
clean_orphaned_objects = true
remove_inactive_player_buildings = false
remove_decay_buildings = true
reindex = true
analyze = true
vacuum = true
```

> [!IMPORTANT]
> - Без кавычек вокруг значений: `db_path = /path/to/db` ✅, не `db_path = "/path/to/db"` ❌
> - Комментарии (`;` или `#`) только на отдельных строках
> - Дефолты чекбоксов берутся из секции `[operations]`

---

## 📝 Логи

Каждый запуск (диагностика, обслуживание, бэкап) сохраняется в файл `logs/conan_toolkit_YYYYMMDD_HHMMSS.log`.

В логе записаны:
- Все сообщения скрипта с timestamp
- Полный вывод `sqlite3` (статистика до/после, результаты диагностики, коды ошибок)
- Действия с бэкапами (создание, ротация, восстановление при ошибке)

**Управление:**

```ini
[paths]
log_dir = ./logs

[logs]
enabled = true              # отключить логирование: false
retention_days = 30         # автоудаление логов старше N дней
```

Старые логи удаляются автоматически при каждом запуске.

---

## 💡 Дополнительные рекомендации

- 🛑 **Отключите Living Settlements** в настройках сервера — главная причина лагов после Enhanced
- ⏳ **Включите Decay Timer** в `ServerSettings.ini` для автоудаления заброшенных построек
- 🔄 **Ежедневный рестарт сервера** — UE5 потребляет память быстрее, чем UE4
- 💾 **Храните бэкапы вне сервера** — на отдельном диске или в облаке

---

## ❓ FAQ

<details>
<summary><b>"The term 'sqlite3' is not recognized..." / "sqlite3: command not found"</b></summary>

Тулкит не может найти `sqlite3`. Возможные причины:

**На Windows:**
- Вы не добавили путь к `sqlite3.exe` в PATH **и** не указали полный путь в `conan_toolkit.ini`
- Если добавили в PATH — закройте текущее окно PowerShell и откройте новое (PATH обновляется только при запуске новых окон)
- Самое простое решение — открыть `conan_toolkit.ini` и прописать полный путь:
  ```ini
  sqlite3_exe = C:\Tools\sqlite3.exe
  ```
  (укажите ваш реальный путь — где у вас лежит `sqlite3.exe`)

**На Linux:**
- Установите: `sudo apt install sqlite3`

См. секцию [Установка SQLite](#-установка-sqlite) для подробностей.
</details>

<details>
<summary><b>"БД заблокирована"</b></summary>

Сервер ещё работает или игра открыта. Закройте их полностью и попробуйте снова.

На Linux можно проверить, кто держит файл:
```bash
fuser /path/to/game_0.db
```
</details>

<details>
<summary><b>"no such table: ..."</b></summary>

Имена таблиц могут измениться в обновлениях Funcom. Проверьте структуру БД:

```bash
sqlite3 /tmp/copy_of_game_0.db ".tables"
```

Если что-то не совпадает — обновите имена таблиц в файлах `sql/`. SQL построен так, что при ошибке БД остаётся целой и автоматически восстанавливается из бэкапа.
</details>

<details>
<summary><b>На Windows: "execution of scripts is disabled on this system"</b></summary>

Это базовая защита PowerShell. Один раз в PowerShell от Администратора:

```powershell
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser
```

Если после этого всё ещё не работает — см. следующие два пункта.
</details>

<details>
<summary><b>На Windows: "file is not digitally signed. You cannot run this script"</b></summary>

Файлы, скачанные с GitHub (через ZIP или git clone), Windows помечает как "пришедшие из интернета" — даже после `Set-ExecutionPolicy RemoteSigned` они блокируются.

Решение — снять блокировку:

```powershell
Unblock-File -Path .\conan_toolkit.ps1
```

Или для всех файлов в папке сразу:

```powershell
Get-ChildItem -Recurse | Unblock-File
```

После этого скрипт запустится. Делать это нужно один раз после скачивания.

**Альтернатива** (без снятия блокировки): запустить с `Bypass`-policy только для текущего сеанса PowerShell:

```powershell
Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope Process
.\conan_toolkit.ps1
```

Закроете окно PowerShell — `Bypass` сбросится автоматически, ваша глобальная политика не изменится.
</details>

<details>
<summary><b>Enhanced изменил схему БД?</b></summary>

Скрипты протестированы на исторической схеме Conan (Legacy). Enhanced (UE5) только что вышел — возможны изменения. Перед прод-запуском **обязательно** прогоните всё на копии БД.
</details>

---

## 🛡️ Безопасность

> [!CAUTION]
> ### Резервные копии — ваша единственная защита
>
> 1. Перед первым запуском — сделайте полный бэкап `game_0.db` и сохраните его отдельно
> 2. Перед каждым крупным изменением — снова бэкап
> 3. Регулярно проверяйте, что бэкапы открываются (`sqlite3 backup.db ".tables"`)
> 4. Храните копии вне сервера — в облаке, на другом VPS, на локальном диске

---

## 📜 Лицензия

MIT — используйте, модифицируйте, делитесь.

## 🙏 Благодарности

- [shauder/conanexilessql](https://github.com/shauder/conanexilessql) — основа SQL-логики
- [A15Bog/conanexilessql](https://github.com/A15Bog/conanexilessql) — скрипты обслуживания
- Сообщество Funcom Forums — за документацию проблемы Living Settlements
