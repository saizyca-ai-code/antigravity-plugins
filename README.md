# Antigravity Plugins Monorepo

個人專用的 **Google Antigravity** 官方規格外掛（MCP Apps / UI Panels / Skills）開發與管理倉庫。

- **安全原則**：所有外掛皆採用 Antigravity 官方 Plugin / MCP App 機制，**絕不修改 `app.asar`、絕不存取 Google OAuth 憑證**。
- **資料分離**：外掛程式碼存放在本 Repo 的 `plugins/<名稱>/`；個人設定、待辦與開發日誌存放在本機 `${PLUGIN_DATA}`，不會混入版本控制。

## 外掛清單

| 外掛名稱 | 說明 | 支援平台 |
| :--- | :--- | :--- |
| `quota-meter` | **Lo-Fi 額度與生產力面板**：純本機讀取 Token 用量（0 額度刷新）、4 款可切換 Lo-Fi 主題背景、時鐘、Windows Clock 風格鬧鐘、待辦清單、開發日誌行事曆 | Windows（免裝 Node / Python） |

---

## 在另一台電腦請 Agent 幫你安裝

直接對另一台電腦的 Antigravity Agent 說：

> 「請依照 https://github.com/saizyca-ai-code/antigravity-plugins 裡的 `AI_INSTALL_GUIDE.md`，幫我安裝 `quota-meter` 外掛。」

---

## 本機手動安裝 / 更新

```powershell
# 查看可安裝的外掛
.\install.ps1 -List

# 安裝單一外掛
.\install.ps1 -Plugin quota-meter

# 安裝全部外掛
.\install.ps1 -All
```

## 開發新外掛的目錄規範

在 `plugins/<新外掛名稱>/` 下建立：
- `plugin.json`（必填：`name`、`description`）
- `mcp_config.json`（若含 MCP Server / MCP App）
- `bin/`、`ui/`、`assets/`、`skills/` 等子目錄

開發完成後執行 `.\install.ps1 -Plugin <新外掛名稱>` 即可部署到本機測試。
