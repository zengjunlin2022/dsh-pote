# AGENTS.md — dsh-pote

## 本地 DSH Desktop 開發測試環境

- 本專案的 DSH runtime 測試固定使用專案根目錄下的 `DSH_TEST/`，版本為 **DSH Desktop `0.3.0-rc.5`** 的官方開發模式（Electron Desktop Development）。整個 `DSH_TEST/` 已被 git 忽略，**不提交、不納入版控**；git 不會備份其中的 sessions、憑證、設定或原始碼修改。
- 官方原始碼 checkout 位於 `DSH_TEST\src\deepseek-harness`，固定 tag `dsh-v0.3.0-rc.5`（commit `42235f1263a2e7bd2e07617d27f498dcbb77a261`、套件版本 `0.3.0-rc.5`）。啟動的是官方 `pnpm run start:desktop` 所跑的 Electron Desktop，不是 `dsh web` 瀏覽器版，也不是全域安裝的 DeepSeek Harness。
- **只屬於 `dsh-pote`**：不得讓 `DSH_HOME`、Electron userData 指向 `~/.dsh`、`~/.dsh/profiles/desktop`、正式安裝的 DeepSeek Harness，或其他專案（含 `D:\02_zengjunlin\DSH_TEST`）的環境。不得共用 profile、electron-data、debug 埠或腳本。
- 本環境固定狀態位置（均由 `scripts` 設定）：
  - `DSH_HOME=DSH_TEST\desktop-home`；Desktop profile 為 `DSH_TEST\desktop-home\profiles\desktop`。
  - `DSH_DESKTOP_USER_DATA_DIR=DSH_TEST\electron-data`（Electron/Chromium 瀏覽器資料）。
  - Debug 埠：main `19429`、renderer `19422`、host `19430`；`DSH_DESKTOP_OPEN_DEVTOOLS=0`。
  - 本地工具：`DSH_TEST\tools` 內 `pnpm@11.28.5`（Node.js `^24.22.3 || >=26.13.1`，本機驗證 `v24.22.3`）。

### 管理指令（在專案根目錄執行）

```powershell
& .\scripts\setup-dsh-test.ps1          # 首次或修復：clone 官方 rc.5 checkout、安裝本地 pnpm、install + build
& .\scripts\start-dsh-test.ps1          # 啟動已建置的 Desktop artifacts（不自動 build）
& .\scripts\status-dsh-test.ps1         # 唯讀狀態：版本、測試 process、renderer、隔離路徑、profile
& .\scripts\stop-dsh-test.ps1           # 只停 DSH_TEST 擁有的測試 process，不碰正式 Desktop
& .\scripts\build-dsh-test.ps1 [-Install] [-SkipDesktop]   # 相依或原始碼變更後重建
& .\scripts\verify-dsh-test.ps1         # 唯讀驗收；全部 PASS 才 exit 0
& .\scripts\install-plugin-dsh-test.ps1 [-Spec <path-or-spec>] [-List]  # 先停止測試 Desktop
```

- `start-dsh-test.ps1` 會為背景的 launcher/Electron 準備一份新的環境：清除父 shell 的 `DSH_*`，設定上面的 `DSH_HOME`、userData、埠與 `DSH_DESKTOP_OPEN_DEVTOOLS=0`，並把本地 `DSH_TEST\tools\node_modules\.bin` 放到 PATH 前面；結束後還原呼叫端環境。它等到 renderer 的 `dsh-app://` 頁面出現才回報 READY。
- `start-dsh-test.ps1` 遇到官方 `start:desktop` 重建 disposable project 時的 Windows 暫態 `EBUSY ... symlink` 會自動等待並重試（預設最多 4 次）；不需要手動清空 `.desktop-build`。
- 同一個測試實例運行中再次執行 `start-dsh-test.ps1` 不會重複啟動。停止一律用 `stop-dsh-test.ps1`；Windows 關閉視窗可能只隱藏到系統匣，不等於結束。不要按名稱批次終止 `electron.exe`、`node.exe` 或 `DeepSeek Harness.exe`，也不要停正式 Desktop。
- 日誌在 `DSH_TEST\logs\`：`build-*.log`、`desktop-dev.out.log`、`desktop-dev.err.log`；可能含本機開發 Host 的 process URL/token 與路徑，不要外貼或提交。狀態在 `DSH_TEST\state\test-desktop.json`（只作啟動 PID/路徑記錄；實際 ownership 以路徑在 `DSH_TEST` 內為準）。
- 第一次啟動會初始化 `DSH_TEST\desktop-home\profiles\desktop` 與 `DSH_TEST\electron-data`，並可能準備 Desktop primary runtime（首次需要網路）。無模型憑證時會停在 Welcome；需要模型時只在啟動前設定程序環境變數（如 `DEEPSEEK_API_KEY`；非 `DSH_*` 變數會保留）或在測試 Desktop 的 Settings/Models 寫入隔離的 `desktop-home` 憑證。不要複製或修改全域 `~/.dsh` 的憑證、sessions、skills 或 profile。

### 插件與開發規則

- 被測插件只安裝到這份測試 Desktop profile；不要安裝到全域 `desktop` profile 或 `~/.dsh`。首次啟動讓 profile 初始化，先用 `stop-dsh-test.ps1` 停止後再安裝。套件 manifest 完成後可用：
  - `& .\scripts\install-plugin-dsh-test.ps1 -Spec link:<本專案套件的絕對路徑>`（或 `-Spec <本地目錄/套件規格>`）；`-List` 可查看目前依賴。
  - 背後的 `scripts\dsh-desktop-cli.mjs` 只提供官方 Desktop carrier 等價的 `manageDesktopProfile` 權限與本地 pnpm；它只操作 `DSH_TEST\desktop-home\profiles\desktop`，不接觸正式安裝的 Desktop。
  - 安裝後用 `start-dsh-test.ps1` 重新啟動測試 Desktop 載入插件。目前專案尚無可安裝的插件 manifest，安裝步驟屬待實際套用的預留流程。
- 修改 DSH 原始碼或插件的 DSH runtime 行為後，依需要執行 `build-dsh-test.ps1`，再停/啟測試 Desktop；`start-dsh-test.ps1` 本身不重建。只對測試環境做變更；不得升級、切換 tag、reset 原始碼或改動正式環境，除非使用者明確要求並更新 `scripts` 與 `docs/runbook.md`。
- 此環境是專案歸屬與 DSH/Electron 狀態的隔離，**不是 OS 沙箱**：Electron/agent/tool 仍依自身權限可存取專案外路徑。隔離範圍、重建、埠、排錯與已驗證證據見 [docs/runbook.md](docs/runbook.md)。
