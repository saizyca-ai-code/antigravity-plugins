# AGENTS.md — Antigravity Plugins 開發規範

本倉庫專門用於開發與管理個人 **Google Antigravity** 官方規格外掛（MCP Apps / UI Panels / Skills），供多台電腦統一同步與安裝。所有在本專案協助開發的 Agent 請遵守以下規範。

---

## 1. 語言與互動
- 與使用者溝通及面板 UI 介面文字預設使用**台灣繁體中文**。

## 2. 資安與架構紅線
- **僅使用官方擴充機制**：所有功能必須透過官方 Plugin / MCP App / Skill / Rule 實作。
- **嚴禁修改宿主主程式**：不可解包或修補 `resources/app.asar`、不可修補官方二進位執行檔。
- **嚴禁存取高敏憑證**：不可掃描官方執行檔提取 OAuth 密鑰、不可讀寫 `state.vscdb` 或系統憑證庫中的 Google OAuth `access_token` / `refresh_token`。
- **更新來源鎖死**：若外掛內建自動更新檢查或一鍵更新，僅允許連線至本倉庫 `saizyca-ai-code/antigravity-plugins`，且需在拉取前檢查 `git status --porcelain`，有未提交修改時必須中止以避免覆蓋開發內容。

## 3. 零 AI 額度消耗設計（MCP Apps）
- 入口工具（如 `open_*`）設定 `com.google.antigravity/ui.entrypoints`（`aux_pane` 與 `global`），並確保傳入空物件 `{}` 時可正常回傳預設資料。
- 所有面板內部互動工具（刷新資料、儲存設定、待辦／日誌寫入、檢查更新、套用更新）一律加上：
  ```json
  "_meta": { "ui": { "visibility": ["app"] } }
  ```
  確保前端直接呼叫本機 MCP Server，**0 Token 消耗**且不佔用模型工具清單上下文。

## 4. Windows 零依賴與 PowerShell 實作避雷
- **免外部依賴優先**：目標 Windows 環境可能未安裝 Node.js 或 Python，建議優先使用 Windows 內建 PowerShell 5.1（`powershell.exe -NoProfile -ExecutionPolicy Bypass`）作為本機 MCP stdio server。
- **UTF-8 無 BOM 處理**：
  - 強制 `[Console]::InputEncoding` 與 `[Console]::OutputEncoding` 為 `New-Object System.Text.UTF8Encoding($false)`。
  - 讀取 stdin 每一行 JSON 前務必執行 `$line = $line.TrimStart([char]0xFEFF)`，避免首筆 `initialize` 請求因 BOM 解析失敗。
  - 輸出 JSON-RPC 時僅用 `[Console]::Out.WriteLine(...)` 與 `Flush()`，禁止在 stdout 混入 `Write-Host` / `Write-Output` 除錯文字。
- **就地覆蓋部署**：MCP Server 執行中會鎖住外掛資料夾句柄，部署時請使用 `.\install.ps1 -Plugin <名稱>`（就地覆蓋檔案，**切勿先刪除目標外掛根目錄**），並呼叫 `RefreshMcpServers` 重載。

## 5. MCP App UI 設計慣例
- **單檔自包含 HTML**：MCP App 預設 CSP 封鎖外部腳本與 CDN；所有 CSS/JS 須內嵌於單一 HTML，資源總大小須遠低於 10 MiB。
- **圖片最佳化注入**：主題背景圖統一壓縮存放於 `plugins/<名稱>/assets/`，由後端在 `resources/read` 時轉成 Base64 注入 HTML，保持原始碼易讀。
- **持久化存於 `${PLUGIN_DATA}`**：iframe 內的 `localStorage` 不持久，所有設定與使用者資料必須透過 `app`-only 工具讀寫 `${PLUGIN_DATA}`（絕不寫入外掛程式碼目錄或 Git 倉庫）。
- **響應式與主題相容**：版面需同時適應窄版 **右側輔助面板（`aux_pane`）** 與寬版 **左側邊欄（`global`）**，並保留「跟隨系統」模式以支援宿主 `styles.variables` 與 `host-context-changed`。

## 6. 目錄結構與發版流程
```text
antigravity-plugins/
├── AGENTS.md              # 本開發規範
├── README.md              # 外掛清單與使用說明
├── AI_INSTALL_GUIDE.md    # 供他機 Agent 執行的標準安裝指南
├── install.ps1            # 本機一鍵部署與刷新腳本
└── plugins/
    └── <plugin-name>/
        ├── plugin.json    # 必填：name, version (SemVer), repo, description
        ├── mcp_config.json
        ├── bin/
        ├── ui/
        └── assets/
```

**每次修改或新增外掛後：**
1. 遞增 `plugins/<plugin-name>/plugin.json` 的 `version`（讓其他電腦的面板能主動偵測更新）。
2. 若為新外掛，同步更新 `README.md` 的外掛清單。
3. 執行 `.\install.ps1 -Plugin <plugin-name>` 並對 MCP Server 做 JSON-RPC stdio 測試驗證。
4. 確認無個人資料混入後再 `git commit` 與 `git push`。

## 7. 本機 Git / GitHub 環境提示
- 本倉庫在 GitHub 上採用 **SHA-256** 物件格式（直接 `git clone` 即可；若手動初始化須帶 `--object-format=sha256`）。
- 若終端機 PATH 未包含 `gh`，本機 GitHub CLI 路徑通常位於 `C:\Program Files\GitHub CLI\gh.exe`。
