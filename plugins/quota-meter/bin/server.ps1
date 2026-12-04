param(
    [string]$DataDir = ""
)

$ErrorActionPreference = "Stop"

# Force UTF-8 without BOM on stdio
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[Console]::InputEncoding = $utf8NoBom
[Console]::OutputEncoding = $utf8NoBom

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$PluginRoot = Split-Path -Parent $ScriptDir
$UiHtmlPath = Join-Path $PluginRoot "ui\app.html"
$ThemesDir = Join-Path $PluginRoot "assets\themes"

if ([string]::IsNullOrWhiteSpace($DataDir)) {
    $DataDir = Join-Path $env:USERPROFILE ".gemini\config\plugin-data\quota-meter"
}
if (-not (Test-Path $DataDir)) {
    New-Item -ItemType Directory -Force -Path $DataDir | Out-Null
}
$SettingsPath = Join-Path $DataDir "settings.json"
$WorkspacePath = Join-Path $DataDir "workspace.json"
$BrainDir = Join-Path $env:USERPROFILE ".gemini\antigravity\brain"
$RepoSlug = "saizyca-ai-code/antigravity-plugins"
$DefaultRepoDir = "C:\Repository\antigravity-plugins"
$PluginName = "quota-meter"

function Get-LocalPluginVersion {
    $pj = Join-Path $PluginRoot "plugin.json"
    if (Test-Path $pj) {
        try {
            $m = [System.IO.File]::ReadAllText($pj, $utf8NoBom) | ConvertFrom-Json
            if ($m.PSObject.Properties["version"] -and $m.version) { return [string]$m.version }
        } catch { }
    }
    return "2.0.0"
}

function Compare-SemVer([string]$RemoteVer, [string]$LocalVer) {
    try {
        $rv = [Version]($RemoteVer -replace '[^0-9\.]', '')
        $lv = [Version]($LocalVer -replace '[^0-9\.]', '')
        return ($rv -gt $lv)
    } catch {
        return ($RemoteVer -ne $LocalVer -and -not [string]::IsNullOrWhiteSpace($RemoteVer))
    }
}

function Invoke-CheckUpdate {
    $localVer = Get-LocalPluginVersion
    $checkedAt = (Get-Date).ToString("HH:mm:ss")
    $gitCmd = Get-Command git -ErrorAction SilentlyContinue

    # Mode 1: Local Git Repo
    if ($gitCmd -and (Test-Path (Join-Path $DefaultRepoDir ".git"))) {
        try {
            $null = & git -C $DefaultRepoDir fetch origin main --quiet 2>&1
            $behindRaw = (& git -C $DefaultRepoDir rev-list --count "HEAD..origin/main" 2>$null)
            $behind = 0
            if ($behindRaw -and [int]::TryParse($behindRaw.Trim(), [ref]$behind)) { }

            $dirtyRaw = (& git -C $DefaultRepoDir status --porcelain 2>$null)
            $isDirty = -not [string]::IsNullOrWhiteSpace(($dirtyRaw -join ""))

            $remoteVer = $localVer
            try {
                $remoteJson = (& git -C $DefaultRepoDir show "origin/main:plugins/$PluginName/plugin.json" 2>$null) -join "`n"
                if ($remoteJson) {
                    $parsed = $remoteJson | ConvertFrom-Json
                    if ($parsed.version) { $remoteVer = [string]$parsed.version }
                }
            } catch { }

            $latestCommit = ""
            try {
                $latestCommit = [string](& git -C $DefaultRepoDir log -1 --format="%s" origin/main 2>$null)
            } catch { }

            $verNewer = Compare-SemVer $remoteVer $localVer
            $hasUpdate = ($behind -gt 0) -or $verNewer

            return [ordered]@{
                ok = $true
                mode = "git"
                localVersion = $localVer
                remoteVersion = $remoteVer
                behindCount = $behind
                hasUpdate = $hasUpdate
                dirty = $isDirty
                latestCommit = $latestCommit
                checkedAt = $checkedAt
            }
        } catch {
            # Fall through to HTTP check
        }
    }

    # Mode 2: HTTPS raw plugin.json fallback
    try {
        $rawUrl = "https://raw.githubusercontent.com/$RepoSlug/main/plugins/$PluginName/plugin.json"
        $resp = Invoke-RestMethod -Uri $rawUrl -TimeoutSec 6 -UseBasicParsing
        $remoteVer = if ($resp.version) { [string]$resp.version } else { $localVer }
        $hasUpdate = Compare-SemVer $remoteVer $localVer
        return [ordered]@{
            ok = $true
            mode = "http"
            localVersion = $localVer
            remoteVersion = $remoteVer
            behindCount = 0
            hasUpdate = $hasUpdate
            dirty = $false
            latestCommit = ""
            checkedAt = $checkedAt
        }
    } catch {
        return [ordered]@{
            ok = $false
            mode = "offline"
            localVersion = $localVer
            remoteVersion = $localVer
            behindCount = 0
            hasUpdate = $false
            dirty = $false
            latestCommit = ""
            error = "無法連線至 GitHub 檢查更新（離線或網路受限）"
            checkedAt = $checkedAt
        }
    }
}

function Invoke-ApplyUpdate {
    $gitCmd = Get-Command git -ErrorAction SilentlyContinue
    $mode = "zip"

    if ($gitCmd -and (Test-Path (Join-Path $DefaultRepoDir ".git"))) {
        $mode = "git"
        $dirtyRaw = (& git -C $DefaultRepoDir status --porcelain 2>$null)
        if (-not [string]::IsNullOrWhiteSpace(($dirtyRaw -join ""))) {
            return [ordered]@{
                ok = $false
                mode = "git"
                error = "本機 Git 倉庫有尚未提交的修改，已中止自動更新以避免覆蓋您的開發內容。請先 commit 或 stash 後再試。"
            }
        }
        $pullOut = & git -C $DefaultRepoDir pull --ff-only origin main 2>&1
        if ($LASTEXITCODE -ne 0) {
            return [ordered]@{
                ok = $false
                mode = "git"
                error = "git pull --ff-only 失敗：" + (($pullOut | Out-String).Trim())
            }
        }
        $srcPluginDir = Join-Path $DefaultRepoDir "plugins\$PluginName"
        if (-not (Test-Path $srcPluginDir)) {
            return [ordered]@{ ok = $false; mode = "git"; error = "倉庫中找不到 plugins/$PluginName" }
        }
        Copy-Item -Path (Join-Path $srcPluginDir "*") -Destination $PluginRoot -Recurse -Force
    } else {
        $tmpDir = Join-Path $env:TEMP ("ag-plugin-upd-" + [Guid]::NewGuid().ToString("N").Substring(0, 8))
        New-Item -ItemType Directory -Force -Path $tmpDir | Out-Null
        try {
            $zipPath = Join-Path $tmpDir "repo.zip"
            $zipUrl = "https://github.com/$RepoSlug/archive/refs/heads/main.zip"
            Invoke-WebRequest -Uri $zipUrl -OutFile $zipPath -TimeoutSec 20 -UseBasicParsing
            Expand-Archive -Path $zipPath -DestinationPath $tmpDir -Force
            $srcPluginDir = Join-Path $tmpDir "antigravity-plugins-main\plugins\$PluginName"
            if (-not (Test-Path $srcPluginDir)) {
                return [ordered]@{ ok = $false; mode = "zip"; error = "下載的壓縮檔中找不到 plugins/$PluginName" }
            }
            Copy-Item -Path (Join-Path $srcPluginDir "*") -Destination $PluginRoot -Recurse -Force
        } catch {
            return [ordered]@{ ok = $false; mode = "zip"; error = "下載更新失敗：" + $_.Exception.Message }
        } finally {
            Remove-Item -Path $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    $newVer = Get-LocalPluginVersion
    return [ordered]@{
        ok = $true
        mode = $mode
        newVersion = $newVer
        message = "已成功更新至 v$newVer！請關閉並重新開啟此面板分頁以載入最新介面。"
    }
}

$ValidThemes = @("pixel-snow", "cute-rainy", "pixel-sunlit", "cute-cyber", "system")

function Get-Settings {
    $defaults = [ordered]@{
        theme = "pixel-snow"
        clock24h = $false
        dailyTokenLimit = 2000000
        monthlyTokenLimit = 30000000
        warningPct = 80
    }
    if (Test-Path $SettingsPath) {
        try {
            $raw = [System.IO.File]::ReadAllText($SettingsPath, $utf8NoBom)
            $parsed = $raw | ConvertFrom-Json
            if ($parsed.theme -in $ValidThemes) {
                $defaults.theme = [string]$parsed.theme
            }
            if ($null -ne $parsed.PSObject.Properties["clock24h"]) {
                $defaults.clock24h = [bool]$parsed.clock24h
            }
            if ($parsed.dailyTokenLimit -and [long]$parsed.dailyTokenLimit -gt 0) {
                $defaults.dailyTokenLimit = [long]$parsed.dailyTokenLimit
            }
            if ($parsed.monthlyTokenLimit -and [long]$parsed.monthlyTokenLimit -gt 0) {
                $defaults.monthlyTokenLimit = [long]$parsed.monthlyTokenLimit
            }
            if ($parsed.warningPct -and [int]$parsed.warningPct -ge 10 -and [int]$parsed.warningPct -le 100) {
                $defaults.warningPct = [int]$parsed.warningPct
            }
        } catch { }
    }
    return $defaults
}

function Save-Settings([object]$ArgsObj) {
    $cur = Get-Settings
    if ($null -ne $ArgsObj) {
        if ($ArgsObj.PSObject.Properties["theme"] -and ($ArgsObj.theme -in $ValidThemes)) {
            $cur.theme = [string]$ArgsObj.theme
        }
        if ($ArgsObj.PSObject.Properties["clock24h"] -and $null -ne $ArgsObj.clock24h) {
            $cur.clock24h = [bool]$ArgsObj.clock24h
        }
        if ($ArgsObj.PSObject.Properties["dailyTokenLimit"] -and [long]$ArgsObj.dailyTokenLimit -gt 0) {
            $cur.dailyTokenLimit = [long]$ArgsObj.dailyTokenLimit
        }
        if ($ArgsObj.PSObject.Properties["monthlyTokenLimit"] -and [long]$ArgsObj.monthlyTokenLimit -gt 0) {
            $cur.monthlyTokenLimit = [long]$ArgsObj.monthlyTokenLimit
        }
        if ($ArgsObj.PSObject.Properties["warningPct"] -and [int]$ArgsObj.warningPct -ge 10 -and [int]$ArgsObj.warningPct -le 100) {
            $cur.warningPct = [int]$ArgsObj.warningPct
        }
    }
    $json = $cur | ConvertTo-Json -Depth 6
    [System.IO.File]::WriteAllText($SettingsPath, $json, $utf8NoBom)
    return $cur
}

function Get-WorkspaceState {
    $defaultState = [ordered]@{
        todos = @(
            [ordered]@{ id = "todo-welcome-1"; text = "檢視今日開發目標與任務"; done = $false; createdAt = (Get-Date).ToString("yyyy-MM-dd") }
        )
        alarms = @(
            [ordered]@{ id = "alarm-1"; hour = 11; minute = 30; label = "訂午餐"; enabled = $false; days = @(1, 2, 3, 4, 5) },
            [ordered]@{ id = "alarm-2"; hour = 17; minute = 30; label = "整理開發日誌"; enabled = $false; days = @(1, 2, 3, 4, 5) }
        )
        devlogs = [ordered]@{}
    }
    if (Test-Path $WorkspacePath) {
        try {
            $raw = [System.IO.File]::ReadAllText($WorkspacePath, $utf8NoBom)
            $parsed = $raw | ConvertFrom-Json
            $todosArr = @()
            if ($null -ne $parsed.PSObject.Properties["todos"] -and $null -ne $parsed.todos) {
                $todosArr = @($parsed.todos)
            }
            $alarmsArr = @()
            if ($null -ne $parsed.PSObject.Properties["alarms"] -and $null -ne $parsed.alarms) {
                $alarmsArr = @($parsed.alarms)
            }
            $devlogsObj = [ordered]@{}
            if ($null -ne $parsed.PSObject.Properties["devlogs"] -and $null -ne $parsed.devlogs) {
                foreach ($p in $parsed.devlogs.PSObject.Properties) {
                    $devlogsObj[$p.Name] = $p.Value
                }
            }
            return [ordered]@{
                todos = $todosArr
                alarms = $alarmsArr
                devlogs = $devlogsObj
            }
        } catch { }
    }
    return $defaultState
}

function Save-WorkspaceState([object]$ArgsObj) {
    $cur = Get-WorkspaceState
    if ($null -ne $ArgsObj) {
        if ($null -ne $ArgsObj.PSObject.Properties["todos"] -and $null -ne $ArgsObj.todos) {
            $cur.todos = @($ArgsObj.todos)
        }
        if ($null -ne $ArgsObj.PSObject.Properties["alarms"] -and $null -ne $ArgsObj.alarms) {
            $cur.alarms = @($ArgsObj.alarms)
        }
        if ($null -ne $ArgsObj.PSObject.Properties["devlogs"] -and $null -ne $ArgsObj.devlogs) {
            $nextLogs = [ordered]@{}
            foreach ($p in $ArgsObj.devlogs.PSObject.Properties) {
                $nextLogs[$p.Name] = $p.Value
            }
            $cur.devlogs = $nextLogs
        }
        if ($null -ne $ArgsObj.PSObject.Properties["devlogDate"] -and -not [string]::IsNullOrWhiteSpace([string]$ArgsObj.devlogDate)) {
            $dateKey = [string]$ArgsObj.devlogDate
            $textVal = if ($null -ne $ArgsObj.PSObject.Properties["devlogText"]) { [string]$ArgsObj.devlogText } else { "" }
            if ([string]::IsNullOrWhiteSpace($textVal)) {
                if ($cur.devlogs.Contains($dateKey)) { $cur.devlogs.Remove($dateKey) }
            } else {
                $cur.devlogs[$dateKey] = [ordered]@{
                    text = $textVal
                    updatedAt = (Get-Date).ToString("yyyy-MM-dd HH:mm")
                }
            }
        }
    }
    $json = $cur | ConvertTo-Json -Depth 10
    [System.IO.File]::WriteAllText($WorkspacePath, $json, $utf8NoBom)
    return $cur
}

function Get-UsageReport([int]$Days = 7) {
    if ($Days -lt 1) { $Days = 7 }
    if ($Days -gt 90) { $Days = 90 }

    $settings = Get-Settings
    $workspace = Get-WorkspaceState
    $now = [DateTimeOffset]::Now
    $todayStr = $now.ToString("yyyy-MM-dd")
    $monthPrefix = $now.ToString("yyyy-MM")
    $cutoffDate = $now.Date.AddDays(-($Days - 1))

    $dailyMap = @{}
    for ($i = $Days - 1; $i -ge 0; $i--) {
        $dStr = $now.Date.AddDays(-$i).ToString("yyyy-MM-dd")
        $dailyMap[$dStr] = [ordered]@{
            date = $dStr
            inputTokens = [long]0
            outputTokens = [long]0
            cacheReadTokens = [long]0
            totalTokens = [long]0
            turns = 0
        }
    }

    $activityDates = @{}
    $todayStats = [ordered]@{ inputTokens = [long]0; outputTokens = [long]0; cacheReadTokens = [long]0; totalTokens = [long]0; turns = 0 }
    $monthStats = [ordered]@{ inputTokens = [long]0; outputTokens = [long]0; cacheReadTokens = [long]0; totalTokens = [long]0; turns = 0 }
    $rangeStats = [ordered]@{ inputTokens = [long]0; outputTokens = [long]0; cacheReadTokens = [long]0; totalTokens = [long]0; turns = 0 }
    $allTimeStats = [ordered]@{ inputTokens = [long]0; outputTokens = [long]0; cacheReadTokens = [long]0; totalTokens = [long]0; turns = 0; conversations = 0 }

    $modelMap = @{}
    $convList = New-Object System.Collections.ArrayList

    if (Test-Path $BrainDir) {
        $dirs = Get-ChildItem -Path $BrainDir -Directory -ErrorAction SilentlyContinue
        foreach ($dir in $dirs) {
            $tPath = Join-Path $dir.FullName ".system_generated\logs\transcript.jsonl"
            if (-not (Test-Path $tPath)) { continue }

            $allTimeStats.conversations++
            $convIn = [long]0
            $convOut = [long]0
            $convCache = [long]0
            $convTurns = 0
            $convLast = $dir.LastWriteTime.ToString("yyyy-MM-dd HH:mm")
            $convLastTs = $dir.LastWriteTime.Ticks
            $convModelCounts = @{}

            try {
                $reader = New-Object System.IO.StreamReader($tPath, $utf8NoBom)
                try {
                    while ($null -ne ($line = $reader.ReadLine())) {
                        if ([string]::IsNullOrWhiteSpace($line)) { continue }
                        if ($line.IndexOf('"input_tokens"') -lt 0 -and $line.IndexOf('"output_tokens"') -lt 0) { continue }
                        try {
                            $entry = $line | ConvertFrom-Json
                        } catch {
                            continue
                        }
                        $inTok = if ($entry.PSObject.Properties["input_tokens"] -and $null -ne $entry.input_tokens) { [long]$entry.input_tokens } else { [long]0 }
                        $outTok = if ($entry.PSObject.Properties["output_tokens"] -and $null -ne $entry.output_tokens) { [long]$entry.output_tokens } else { [long]0 }
                        $cacheTok = if ($entry.PSObject.Properties["cache_read_tokens"] -and $null -ne $entry.cache_read_tokens) { [long]$entry.cache_read_tokens } else { [long]0 }
                        $totTok = $inTok + $outTok

                        $convIn += $inTok
                        $convOut += $outTok
                        $convCache += $cacheTok
                        $convTurns++

                        $allTimeStats.inputTokens += $inTok
                        $allTimeStats.outputTokens += $outTok
                        $allTimeStats.cacheReadTokens += $cacheTok
                        $allTimeStats.totalTokens += $totTok
                        $allTimeStats.turns++

                        $modelName = if ($entry.PSObject.Properties["model"] -and -not [string]::IsNullOrWhiteSpace([string]$entry.model)) { [string]$entry.model } else { "unknown" }
                        if (-not $convModelCounts.ContainsKey($modelName)) { $convModelCounts[$modelName] = 0 }
                        $convModelCounts[$modelName]++

                        $entryDateStr = $todayStr
                        $entryLocal = $now
                        if ($entry.PSObject.Properties["created_at"] -and $entry.created_at) {
                            try {
                                $parsedDt = [DateTimeOffset]::Parse([string]$entry.created_at).ToLocalTime()
                                $entryLocal = $parsedDt
                                $entryDateStr = $parsedDt.ToString("yyyy-MM-dd")
                                if ($parsedDt.LocalDateTime.Ticks -gt $convLastTs) {
                                    $convLastTs = $parsedDt.LocalDateTime.Ticks
                                    $convLast = $parsedDt.ToString("yyyy-MM-dd HH:mm")
                                }
                            } catch { }
                        }

                        if (-not $activityDates.ContainsKey($entryDateStr)) {
                            $activityDates[$entryDateStr] = [long]0
                        }
                        $activityDates[$entryDateStr] += $totTok

                        if ($entryDateStr -eq $todayStr) {
                            $todayStats.inputTokens += $inTok
                            $todayStats.outputTokens += $outTok
                            $todayStats.cacheReadTokens += $cacheTok
                            $todayStats.totalTokens += $totTok
                            $todayStats.turns++
                        }

                        if ($entryDateStr.StartsWith($monthPrefix)) {
                            $monthStats.inputTokens += $inTok
                            $monthStats.outputTokens += $outTok
                            $monthStats.cacheReadTokens += $cacheTok
                            $monthStats.totalTokens += $totTok
                            $monthStats.turns++
                        }

                        if ($entryLocal.Date -ge $cutoffDate) {
                            $rangeStats.inputTokens += $inTok
                            $rangeStats.outputTokens += $outTok
                            $rangeStats.cacheReadTokens += $cacheTok
                            $rangeStats.totalTokens += $totTok
                            $rangeStats.turns++

                            if ($dailyMap.ContainsKey($entryDateStr)) {
                                $b = $dailyMap[$entryDateStr]
                                $b.inputTokens += $inTok
                                $b.outputTokens += $outTok
                                $b.cacheReadTokens += $cacheTok
                                $b.totalTokens += $totTok
                                $b.turns++
                            }

                            if (-not $modelMap.ContainsKey($modelName)) {
                                $modelMap[$modelName] = [ordered]@{
                                    model = $modelName
                                    inputTokens = [long]0
                                    outputTokens = [long]0
                                    cacheReadTokens = [long]0
                                    totalTokens = [long]0
                                    turns = 0
                                }
                            }
                            $m = $modelMap[$modelName]
                            $m.inputTokens += $inTok
                            $m.outputTokens += $outTok
                            $m.cacheReadTokens += $cacheTok
                            $m.totalTokens += $totTok
                            $m.turns++
                        }
                    }
                } finally {
                    $reader.Dispose()
                }
            } catch { }

            if ($convTurns -gt 0) {
                $topModel = ($convModelCounts.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 1).Key
                [void]$convList.Add([ordered]@{
                    id = $dir.Name
                    shortId = $dir.Name.Substring(0, [Math]::Min(8, $dir.Name.Length))
                    lastActive = $convLast
                    lastTs = $convLastTs
                    turns = $convTurns
                    inputTokens = $convIn
                    outputTokens = $convOut
                    cacheReadTokens = $convCache
                    totalTokens = ($convIn + $convOut)
                    topModel = $topModel
                })
            }
        }
    }

    $dailyArr = @($dailyMap.Values | Sort-Object { $_.date })
    $modelsArr = @($modelMap.Values | Sort-Object { $_.totalTokens } -Descending)
    $recentConvs = @($convList | Sort-Object { $_.lastTs } -Descending | Select-Object -First 10)

    return [ordered]@{
        generatedAt = $now.ToString("yyyy-MM-dd HH:mm:ss")
        version = (Get-LocalPluginVersion)
        days = $Days
        settings = $settings
        workspace = $workspace
        activityDates = $activityDates
        today = $todayStats
        month = $monthStats
        range = $rangeStats
        allTime = $allTimeStats
        daily = $dailyArr
        models = $modelsArr
        conversations = $recentConvs
    }
}

function Build-AppHtml {
    $htmlText = [System.IO.File]::ReadAllText($UiHtmlPath, $utf8NoBom)
    $themeMap = [ordered]@{}
    foreach ($tKey in @("pixel-snow", "cute-rainy", "pixel-sunlit", "cute-cyber")) {
        $imgPath = Join-Path $ThemesDir ($tKey + ".jpg")
        if (Test-Path $imgPath) {
            $bytes = [System.IO.File]::ReadAllBytes($imgPath)
            $themeMap[$tKey] = "data:image/jpeg;base64," + [Convert]::ToBase64String($bytes)
        }
    }
    $themeJson = $themeMap | ConvertTo-Json -Compress
    return $htmlText.Replace("/*__THEME_IMAGES_JSON__*/{}", $themeJson)
}

function Send-Json([object]$Obj) {
    $json = $Obj | ConvertTo-Json -Depth 12 -Compress
    [Console]::Out.WriteLine($json)
    [Console]::Out.Flush()
}

function Send-Result($Id, $ResultObj) {
    Send-Json ([ordered]@{
        jsonrpc = "2.0"
        id = $Id
        result = $ResultObj
    })
}

function Send-Error($Id, [int]$Code, [string]$Message) {
    Send-Json ([ordered]@{
        jsonrpc = "2.0"
        id = $Id
        error = [ordered]@{
            code = $Code
            message = $Message
        }
    })
}

$AppUri = "ui://quota-meter/app.html"

$ToolsList = @(
    [ordered]@{
        name = "open_quota_meter"
        title = "Lo-Fi 額度與生產力面板"
        description = "開啟繁體中文 Lo-Fi 風格額度與生產力儀表板（含 Token 額度、待辦清單、開發日誌行事曆、時鐘與鬧鐘，支援多背景主題切換）。"
        inputSchema = [ordered]@{
            type = "object"
            properties = [ordered]@{
                days = [ordered]@{
                    type = "integer"
                    description = "統計天數（預設 7 天，可選 1~90）"
                }
            }
        }
        _meta = [ordered]@{
            ui = [ordered]@{
                resourceUri = $AppUri
            }
            "com.google.antigravity/ui" = [ordered]@{
                entrypoints = @(
                    [ordered]@{ type = "aux_pane"; title = "Lo-Fi 額度面板" },
                    [ordered]@{ type = "global"; title = "Lo-Fi 額度面板" }
                )
            }
        }
    },
    [ordered]@{
        name = "get_usage_data"
        title = "取得本機用量與工作區資料"
        description = "僅供儀表板 UI 呼叫以刷新本機 Token 用量、待辦清單、鬧鐘與開發日誌。"
        inputSchema = [ordered]@{
            type = "object"
            properties = [ordered]@{
                days = [ordered]@{ type = "integer" }
            }
        }
        _meta = [ordered]@{
            ui = [ordered]@{
                visibility = @("app")
            }
        }
    },
    [ordered]@{
        name = "save_settings"
        title = "儲存儀表板設定"
        description = "僅供儀表板 UI 呼叫以儲存主題、時鐘制式與額度上限設定。"
        inputSchema = [ordered]@{
            type = "object"
            properties = [ordered]@{
                theme = [ordered]@{ type = "string" }
                clock24h = [ordered]@{ type = "boolean" }
                dailyTokenLimit = [ordered]@{ type = "integer" }
                monthlyTokenLimit = [ordered]@{ type = "integer" }
                warningPct = [ordered]@{ type = "integer" }
            }
        }
        _meta = [ordered]@{
            ui = [ordered]@{
                visibility = @("app")
            }
        }
    },
    [ordered]@{
        name = "save_workspace"
        title = "儲存生產力工具資料"
        description = "僅供儀表板 UI 呼叫以儲存待辦清單、鬧鐘或開發日誌。"
        inputSchema = [ordered]@{
            type = "object"
            properties = [ordered]@{
                todos = [ordered]@{ type = "array" }
                alarms = [ordered]@{ type = "array" }
                devlogDate = [ordered]@{ type = "string" }
                devlogText = [ordered]@{ type = "string" }
            }
        }
        _meta = [ordered]@{
            ui = [ordered]@{
                visibility = @("app")
            }
        }
    },
    [ordered]@{
        name = "check_update"
        title = "檢查外掛更新"
        description = "僅供儀表板 UI 呼叫，比對本機與 GitHub 倉庫版本（不經過 AI 模型）。"
        inputSchema = [ordered]@{ type = "object"; properties = [ordered]@{} }
        _meta = [ordered]@{ ui = [ordered]@{ visibility = @("app") } }
    },
    [ordered]@{
        name = "apply_update"
        title = "執行外掛安全更新"
        description = "僅供儀表板 UI 呼叫，從固定 GitHub 倉庫安全拉取並套用更新（不覆蓋個人資料）。"
        inputSchema = [ordered]@{ type = "object"; properties = [ordered]@{} }
        _meta = [ordered]@{ ui = [ordered]@{ visibility = @("app") } }
    }
)

$ResourcesList = @(
    [ordered]@{
        uri = $AppUri
        name = "Lo-Fi 額度與生產力面板 UI"
        description = "繁體中文 Lo-Fi 風格額度與生產力儀表板（4 款可切換背景主題）"
        mimeType = "text/html;profile=mcp-app"
        _meta = [ordered]@{
            ui = [ordered]@{
                prefersBorder = $false
            }
        }
    }
)

while ($null -ne ($line = [Console]::In.ReadLine())) {
    $line = $line.TrimStart([char]0xFEFF)
    if ([string]::IsNullOrWhiteSpace($line)) { continue }

    $req = $null
    try {
        $req = $line | ConvertFrom-Json
    } catch {
        continue
    }

    $hasId = ($null -ne $req.PSObject.Properties["id"])
    $id = if ($hasId) { $req.id } else { $null }
    $method = if ($req.PSObject.Properties["method"]) { [string]$req.method } else { "" }

    try {
        switch ($method) {
            "initialize" {
                $protoVer = "2024-11-05"
                if ($req.params -and $req.params.PSObject.Properties["protocolVersion"] -and $req.params.protocolVersion) {
                    $protoVer = [string]$req.params.protocolVersion
                }
                Send-Result $id ([ordered]@{
                    protocolVersion = $protoVer
                    capabilities = [ordered]@{
                        tools = [ordered]@{}
                        resources = [ordered]@{}
                    }
                    serverInfo = [ordered]@{
                        name = "quota-meter"
                        version = "2.0.0"
                    }
                })
            }
            "notifications/initialized" { }
            "ping" {
                if ($hasId) { Send-Result $id ([ordered]@{}) }
            }
            "tools/list" {
                Send-Result $id ([ordered]@{ tools = $ToolsList })
            }
            "resources/list" {
                Send-Result $id ([ordered]@{ resources = $ResourcesList })
            }
            "resources/read" {
                $uri = if ($req.params -and $req.params.PSObject.Properties["uri"]) { [string]$req.params.uri } else { "" }
                if ($uri -eq $AppUri) {
                    if (-not (Test-Path $UiHtmlPath)) {
                        Send-Error $id -32602 "UI HTML resource not found"
                    } else {
                        $htmlText = Build-AppHtml
                        Send-Result $id ([ordered]@{
                            contents = @(
                                [ordered]@{
                                    uri = $AppUri
                                    mimeType = "text/html;profile=mcp-app"
                                    text = $htmlText
                                    _meta = [ordered]@{
                                        ui = [ordered]@{
                                            prefersBorder = $false
                                        }
                                    }
                                }
                            )
                        })
                    }
                } else {
                    Send-Error $id -32602 "Unknown resource URI: $uri"
                }
            }
            "tools/call" {
                $toolName = if ($req.params -and $req.params.PSObject.Properties["name"]) { [string]$req.params.name } else { "" }
                $toolArgs = if ($req.params -and $req.params.PSObject.Properties["arguments"]) { $req.params.arguments } else { $null }

                if ($toolName -eq "open_quota_meter" -or $toolName -eq "get_usage_data") {
                    $days = 7
                    if ($toolArgs -and $toolArgs.PSObject.Properties["days"] -and $toolArgs.days) {
                        $days = [int]$toolArgs.days
                    }
                    $report = Get-UsageReport -Days $days
                    $summaryText = "Lo-Fi 額度與生產力面板（近 $($report.days) 天）：今日消耗 $($report.today.totalTokens) tokens（$($report.today.turns) 輪），本月累計 $($report.month.totalTokens) tokens。"
                    Send-Result $id ([ordered]@{
                        content = @(
                            [ordered]@{
                                type = "text"
                                text = $summaryText
                            }
                        )
                        structuredContent = $report
                    })
                } elseif ($toolName -eq "save_settings") {
                    $saved = Save-Settings $toolArgs
                    Send-Result $id ([ordered]@{
                        content = @(
                            [ordered]@{
                                type = "text"
                                text = "設定已儲存（主題：$($saved.theme)）。"
                            }
                        )
                        structuredContent = [ordered]@{
                            ok = $true
                            settings = $saved
                        }
                    })
                } elseif ($toolName -eq "save_workspace") {
                    $savedWs = Save-WorkspaceState $toolArgs
                    Send-Result $id ([ordered]@{
                        content = @(
                            [ordered]@{
                                type = "text"
                                text = "工作區資料已儲存。"
                            }
                        )
                        structuredContent = [ordered]@{
                            ok = $true
                            workspace = $savedWs
                        }
                    })
                } elseif ($toolName -eq "check_update") {
                    $upd = Invoke-CheckUpdate
                    Send-Result $id ([ordered]@{
                        content = @(
                            [ordered]@{
                                type = "text"
                                text = if ($upd.hasUpdate) { "發現新版本 v$($upd.remoteVersion)" } else { "目前已是最新版本 v$($upd.localVersion)" }
                            }
                        )
                        structuredContent = $upd
                    })
                } elseif ($toolName -eq "apply_update") {
                    $resUpd = Invoke-ApplyUpdate
                    Send-Result $id ([ordered]@{
                        content = @(
                            [ordered]@{
                                type = "text"
                                text = if ($resUpd.ok) { $resUpd.message } else { $resUpd.error }
                            }
                        )
                        structuredContent = $resUpd
                    })
                } else {
                    Send-Error $id -32601 "Unknown tool: $toolName"
                }
            }
            default {
                if ($hasId) {
                    Send-Error $id -32601 "Method not found: $method"
                }
            }
        }
    } catch {
        if ($hasId) {
            Send-Error $id -32603 ("Internal error: " + $_.Exception.Message)
        }
    }
}
