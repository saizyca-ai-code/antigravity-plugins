<#
.SYNOPSIS
    安全安裝 Antigravity 自製外掛至本機 ~/.gemini/config/plugins/。
    絕不修改官方主程式 (app.asar)，不存取任何帳號憑證。

.EXAMPLE
    .\install.ps1 -List
    .\install.ps1 -Plugin quota-meter
    .\install.ps1 -All
#>
param(
    [string]$Plugin = "",
    [switch]$All,
    [switch]$List
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$PluginsSrcRoot = Join-Path $RepoRoot "plugins"
$TargetRoot = Join-Path $env:USERPROFILE ".gemini\config\plugins"

if (-not (Test-Path $PluginsSrcRoot)) {
    Write-Error "找不到 plugins 目錄：$PluginsSrcRoot"
    exit 1
}

$available = Get-ChildItem -Path $PluginsSrcRoot -Directory | Where-Object {
    Test-Path (Join-Path $_.FullName "plugin.json")
}

if ($List -or (-not $All -and [string]::IsNullOrWhiteSpace($Plugin))) {
    Write-Host "可安裝的外掛清單：" -ForegroundColor Cyan
    foreach ($dir in $available) {
        $meta = Get-Content (Join-Path $dir.FullName "plugin.json") -Raw -Encoding UTF8 | ConvertFrom-Json
        Write-Host ("  - {0} : {1}" -f $dir.Name, $meta.description)
    }
    Write-Host "`n用法：.\install.ps1 -Plugin <名稱>  或  .\install.ps1 -All"
    exit 0
}

$toInstall = @()
if ($All) {
    $toInstall = $available
} else {
    $match = $available | Where-Object { $_.Name -eq $Plugin }
    if (-not $match) {
        Write-Error "找不到名為 '$Plugin' 的外掛。請執行 .\install.ps1 -List 查看可用清單。"
        exit 1
    }
    $toInstall = @($match)
}

New-Item -ItemType Directory -Force -Path $TargetRoot | Out-Null

foreach ($dir in $toInstall) {
    $dest = Join-Path $TargetRoot $dir.Name
    if (Test-Path $dest) {
        Remove-Item -Path $dest -Recurse -Force
    }
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    Copy-Item -Path (Join-Path $dir.FullName "*") -Destination $dest -Recurse -Force
    Write-Host ("[已安裝] {0} -> {1}" -f $dir.Name, $dest) -ForegroundColor Green

    # 若在 Antigravity 終端機內執行，嘗試即時刷新 MCP Server
    if ($env:ANTIGRAVITY_CSRF_TOKEN) {
        $lsAddr = if ($env:ANTIGRAVITY_LS_ADDRESS) { $env:ANTIGRAVITY_LS_ADDRESS } else { "localhost:5387" }
        $serverName = "{0}_{0}" -f $dir.Name
        try {
            $headers = @{
                "Content-Type" = "application/json"
                "x-codeium-csrf-token" = $env:ANTIGRAVITY_CSRF_TOKEN
            }
            Invoke-RestMethod -Uri "http://$lsAddr/exa.language_server_pb.LanguageServerService/RefreshMcpServers" `
                -Method Post -Headers $headers -Body (@{ serverName = $serverName } | ConvertTo-Json -Compress) | Out-Null
            Write-Host ("[已刷新] MCP Server: {0}" -f $serverName) -ForegroundColor Cyan
        } catch {
            Write-Host "[提示] 若面板未立即出現，請在 Antigravity 的 MCP Servers 設定重整或重開視窗。" -ForegroundColor Yellow
        }
    }
}

Write-Host "`n完成！請從 Antigravity 右側輔助面板「+」選單或左側邊欄開啟面板。" -ForegroundColor Green
