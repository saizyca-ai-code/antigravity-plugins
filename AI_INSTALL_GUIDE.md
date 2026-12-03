# AI Agent 自動安裝指南（AI_INSTALL_GUIDE.md）

本文件專供 **Antigravity Agent** 在另一台電腦自動安裝本倉庫中的指定外掛。

## 安全保證
- 所有外掛僅複製到官方標準目錄 `%USERPROFILE%\.gemini\config\plugins\<plugin-name>\`。
- **不會**修改 Antigravity 主程式（`app.asar`）、**不會**存取帳號或 OAuth 憑證、**不需要**關閉 Antigravity。

---

## 安裝步驟

### 步驟 1：取得本倉庫（優先使用 Git，無 Git 改用 ZIP）

建議本機同步目錄：`C:\Repository\antigravity-plugins`（若目錄已存在則直接 `git pull`）：

```powershell
$repoDir = "C:\Repository\antigravity-plugins"
if (Test-Path (Join-Path $repoDir ".git")) {
    git -C $repoDir pull --ff-only
} elseif (Get-Command git -ErrorAction SilentlyContinue) {
    New-Item -ItemType Directory -Force -Path (Split-Path $repoDir) | Out-Null
    git clone https://github.com/saizyca-ai-code/antigravity-plugins.git $repoDir
} else {
    $zip = Join-Path $env:TEMP "antigravity-plugins.zip"
    Invoke-WebRequest -Uri "https://github.com/saizyca-ai-code/antigravity-plugins/archive/refs/heads/main.zip" -OutFile $zip -UseBasicParsing
    Expand-Archive -Path $zip -DestinationPath $env:TEMP -Force
    New-Item -ItemType Directory -Force -Path (Split-Path $repoDir) | Out-Null
    Move-Item -Path (Join-Path $env:TEMP "antigravity-plugins-main") -Destination $repoDir -Force
}
```

### 步驟 2：執行安裝腳本

- 若使用者指定某個外掛（例如 `quota-meter`）：
  ```powershell
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\Repository\antigravity-plugins\install.ps1" -Plugin quota-meter
  ```
- 若使用者要安裝全部外掛：
  ```powershell
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\Repository\antigravity-plugins\install.ps1" -All
  ```

### 步驟 3：回報使用者
告知使用者：
1. 已安裝的外掛名稱與路徑（`%USERPROFILE%\.gemini\config\plugins\<name>`）。
2. 可直接從 Antigravity 右側輔助面板 **`+`** 選單或左側邊欄開啟面板（若未立即出現，重開視窗或在 MCP Servers 設定重新整理即可）。
