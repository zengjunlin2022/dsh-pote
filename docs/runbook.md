# 本地 DSH Desktop 0.3.0-rc.5 開發測試環境 Runbook（dsh-pote）

這份文件說明 `dsh-pote` 專案專用的本地 **DSH Desktop（Electron）開發測試環境**：固定版本、目錄、隔離方式、建置、啟動、停止、插件安裝、驗證與排錯。此環境是 Electron Desktop Development，不是 `dsh web` 瀏覽器版，也不是正式安裝的 DeepSeek Harness。

## 1. 版本、範圍與原則

- 環境根目錄：`<本專案根目錄>\DSH_TEST`。整個目錄列於根目錄 [.gitignore](../.gitignore) 的 `/DSH_TEST/`，**不進版控、不提交**。
- 唯一用途：`dsh-pote` 專案的本地 Desktop runtime 測試。**不得與其他專案／插件共用**（包括機器上既有的 `D:\02_zengjunlin\DSH_TEST`），也不得連到正式 `~/.dsh`。
- 官方原始碼 checkout：`DSH_TEST\src\deepseek-harness`，來源 `https://github.com/deepseek-ai/deepseek-harness.git`，tag `dsh-v0.3.0-rc.5`，commit `42235f1263a2e7bd2e07617d27f498dcbb77a261`。
- 版本：checkout 的 `@deepseek-ai/dsh-root`、`@deepseek-ai/dsh-desktop`、`@deepseek-ai/dsh` 等工作區套件皆為 **`0.3.0-rc.5`**；以官方 `pnpm run start:desktop` 啟動建置好的 Desktop 開發 artifacts。

| 元件 | 釘選／驗證版本 | 位置與說明 |
| --- | --- | --- |
| DSH Desktop／Harness | `0.3.0-rc.5`（tag `dsh-v0.3.0-rc.5`） | `DSH_TEST\src\deepseek-harness`，commit 已固定 |
| Node.js | 本機驗證 `v24.22.3`；需求 `^24.22.3 \|\| >=26.13.1` | 啟動腳本會先驗證版本 |
| pnpm | `11.28.5`（官方 repo `packageManager` 釘選） | 專案內 `DSH_TEST\tools\node_modules\pnpm\bin\pnpm.cjs` |
| npm | 系統既有版本 | 只用於首次安裝本地 pnpm，之後不再用 |
| git | 系統既有版本 | 只用於 clone、版本／tag 檢查 |

**不在本次範圍**：正式 Desktop 的安裝、升級、簽章打包或發佈；非 Windows 平台；實際模型 API 呼叫（另需使用者金鑰）；Computer Use 的 .NET 視窗動畫元件（建置時若無 .NET SDK 會依官方行為略過）。

## 2. 目錄與責任

```text
dsh-pote/
├─ AGENTS.md                             專案測試規則
├─ docs/runbook.md                       本文件
├─ scripts/                              專案管理腳本（目前尚未提交）
│  ├─ _dsh-test-env.ps1                  共用設定、環境快照、process ownership 與埠檢查
│  ├─ setup-dsh-test.ps1                 clone 官方 tag、安裝本地 pnpm、初始化資料夾與首次 build
│  ├─ build-dsh-test.ps1                 pnpm install／build:artifacts／Desktop shell build
│  ├─ start-dsh-test.ps1                 以官方 start:desktop 啟動隔離的 Desktop
│  ├─ status-dsh-test.ps1                唯讀狀態
│  ├─ stop-dsh-test.ps1                  只停 DSH_TEST 擁有的測試 process
│  ├─ verify-dsh-test.ps1                唯讀驗收（PASS/FAIL，exit code 0/1）
│  ├─ install-plugin-dsh-test.ps1        安裝／列出測試 Desktop profile 的插件（先停止 Desktop）
│  └─ dsh-desktop-cli.mjs                測試 profile 的 Desktop CLI carrier 橋接（本地 pnpm）
└─ DSH_TEST/                             全部 git-ignored，不提交
   ├─ src/deepseek-harness/              官方 checkout（tag dsh-v0.3.0-rc.5，depth 1）
   ├─ tools/                             本地 pnpm 11.28.5 與 npm cache
   ├─ desktop-home/                      DSH_HOME：profiles\desktop、sessions、設定、憑證等
   ├─ electron-data/                     DSH_DESKTOP_USER_DATA_DIR：Electron/Chromium 資料
   ├─ logs/                              build-*.log、desktop-dev.out.log、desktop-dev.err.log
   └─ state/test-desktop.json            最近一次 start 的 launcher PID/建立時間/埠/路徑
```

`scripts/`、`AGENTS.md`、`docs/runbook.md`、`.gitignore` 是專案檔案（目前尚未提交）；`DSH_TEST/` 全部是可由腳本重建的本機狀態。

## 3. 隔離設計

`scripts/_dsh-test-env.ps1` 與各管理腳本只操作 `DSH_TEST` 根目錄內的路徑，使用專案相對路徑（`$PSScriptRoot`），不寫死其他專案或正式環境。

| 項目 | 測試環境（本專案） | 正式安裝的 Desktop／其他環境 | 隔離方式 |
| --- | --- | --- | --- |
| DSH 家目錄 | `DSH_TEST\desktop-home` | `C:\Users\sanny\.dsh` | start 前清除所有繼承的 `DSH_*`，只設定測試的 `DSH_HOME` |
| Desktop profile | `desktop-home\profiles\desktop` | `~\.dsh\profiles\desktop` | 由隔離的 `DSH_HOME` 推導，不共用 profile lock／node_modules |
| Electron userData | `DSH_TEST\electron-data` | `%APPDATA%\@deepseek-ai\dsh-desktop` | `DSH_DESKTOP_USER_DATA_DIR`；Electron 的 single-instance lock 隨不同 userData 分離 |
| 程式碼／Electron | `DSH_TEST\src\deepseek-harness` 內的開發依賴與 artifacts | 安裝於 `Programs\DeepSeek Harness` 的正式應用 | 只以本地 checkout 的 pnpm 與 `start:desktop` 啟動 |
| 除錯埠 | main `19429`、renderer `19422`、host `19430` | 開發預設 9229／9222／9230；本機另有 `D:\02_zengjunlin\DSH_TEST` 使用 19229／19222／19230 | 以 `DSH_DESKTOP_*_INSPECT_PORT`／`DSH_DESKTOP_RENDERER_DEBUG_PORT` 指定互不重疊的埠 |
| DevTools | `DSH_DESKTOP_OPEN_DEVTOOLS=0` | dev:desktop 預設開啟 | 避免自動彈出 Chromium DevTools |
| 插件 | 只安裝到本環境 `desktop-home\profiles\desktop` | 不安裝到正式 profile／`~/.dsh` | `install-plugin-dsh-test.ps1` 先確認測試 Desktop 已停止且 profile 存在 |

其他環境與邊界：

- 啟動與建置腳本先快照目前 process 的 `DSH_*`、`ELECTRON_RUN_AS_NODE`、`npm_config_store_dir`、`CI`、`PATH`，在 `try/finally` 還原呼叫端環境；子 launcher/Electron 只繼承隔離後的新環境。非 `DSH_*` 的 `DEEPSEEK_API_KEY`、代理設定等會照常傳入。
- 官方 `start:desktop`／`dev:desktop` 自己會在子 process 設定 `DSH_DESKTOP_PRIMARY_RUNTIME_DIR` 等開發專用值；腳本不寫死或共用這些檔案到其他環境。
- 所有權：只有執行檔路徑或命令列指向本專案 `DSH_TEST\` 的 process 才算測試 process；`stop` 排除自己和祖先鏈，逐個 PID 驗證建立時間後才會強制停止。正式 `DeepSeek Harness.exe` 與其他 `DSH_TEST` 不在此前綴內，因此不會被選中。
- 這是專案歸屬與 DSH/Electron 狀態的隔離，**不是 OS 沙箱**：測試 Desktop 內建的 agent、shell、插件仍以你自己的 Windows 帳號權限執行，可存取專案以外的路徑。若要限制檔案存取，需另用系統帳號、容器或 VM。
- pnpm/npm 的內容快取、系統暫存目錄可能由機器上的工具共用；DSH 的 profile、sessions、credentials、userData、logs、Electron locks 都在 `DSH_TEST` 內。`DSH_TEST` 被 git 忽略，不代表它有備份。

## 4. 依賴與首次設定

前置條件：Windows x64、PowerShell 5.1+（建議 PowerShell 7）、Node.js 符合 `^24.22.3 || >=26.13.1`、`npm`、`git`，以及可連線 GitHub／npm registry（必要時設定代理）。首次 Desktop 啟動另可能需要下載官方 primary runtime，需保留網路與時間；本機已具備 Node `v24.22.3`。

在專案根目錄執行一鍵設定（全新 clone 或修復）：

```powershell
& .\scripts\setup-dsh-test.ps1
```

它會：

1. 若 `DSH_TEST\src\deepseek-harness` 不存在，執行 `git clone --depth 1 --branch dsh-v0.3.0-rc.5 --single-branch https://github.com/deepseek-ai/deepseek-harness.git` 到該目錄；已存在時驗證套件名稱、版本與 HEAD commit 必須符合釘選。**不會刪除或重置你既有的原始碼修改**（若有本地修改，setup 會提示，build 會包含它們）。
2. 在 `DSH_TEST\tools` 寫入固定 manifest 並安裝本地 `pnpm@11.28.5`，再驗證版本。
3. 建立 `DSH_TEST\desktop-home`、`electron-data`、`logs`、`state`（已存在則保留）。
4. 呼叫 `build-dsh-test.ps1 -Install`：`pnpm install --frozen-lockfile`、`build:artifacts`、`@deepseek-ai/dsh-desktop` build（結果記錄到 `DSH_TEST\logs\build-<timestamp>.log`）。

只想先準備 checkout／工具或重建時可拆開：

```powershell
& .\scripts\setup-dsh-test.ps1 -SkipBuild     # clone、安裝 pnpm、建立資料夾，不 build
& .\scripts\build-dsh-test.ps1 -Install       # 安裝依賴並建置 artifacts
& .\scripts\build-dsh-test.ps1                # 只重建（已安裝依賴；不加 -Install）
& .\scripts\build-dsh-test.ps1 -SkipDesktop   # 只 build:artifacts，不重建 Electron shell（進階）
```

本機首次建置實測約需數分鐘；若沒有 .NET SDK，官方 build 會印出略過 `cua-animations` 的訊息（Computer Use 視窗邊框／指標元件），不影響本次 Desktop 啟動與 plugins 驗證。若需要該動畫元件，需自行安裝 .NET SDK 後另建。

## 5. 啟動、狀態、停止

### 5.1 啟動 Desktop 開發實例

```powershell
& .\scripts\start-dsh-test.ps1
# 首次啟動 primary runtime 較久時可增加等待秒數（預設 600）
& .\scripts\start-dsh-test.ps1 -TimeoutSeconds 900
```

- 腳本以 `node <DSH_TEST\tools\...\pnpm.cjs> run start:desktop` 在 `DSH_TEST\src\deepseek-harness` 啟動官方開發 Desktop，背景執行，stdout/stderr 分別寫入 `DSH_TEST\logs\desktop-dev.out.log`、`desktop-dev.err.log`。
- 它以 `DSH_HOME`、`DSH_DESKTOP_USER_DATA_DIR`、三個 debug 埠與 `DSH_DESKTOP_OPEN_DEVTOOLS=0` 啟動子樹。等到 renderer 出現 `dsh-app://` 頁面才輸出 `[DSH_TEST] READY`；之後 Electron 視窗獨立於 shell，關閉 shell 不會關掉 Desktop。
- 官方 `start:desktop` 每次會重建 `.desktop-build\development\project` 的 junction；Windows 偶發 `EBUSY ... symlink`。`start-dsh-test.ps1` 會在確認 launcher 已結束且沒有測試所屬 process 後自動等待並重試（預設 `-MaxAttempts 4`，每次為 2～4 秒），不需手動刪除 `.desktop-build`。若是 timeout 或非此類錯誤，仍直接失敗。
- 同一測試環境已在執行時再次執行會回報 already running 並 exit 0，不會重開。若發現殘留測試 process 而無 Electron，腳本要求先用 `stop` 或 `status` 檢查。
- 第一次啟動會在 `DSH_TEST\desktop-home\profiles\desktop` 初始化 Desktop profile，在 `DSH_TEST\electron-data` 建 Chromium 資料，並準備 checkout 內的 `.desktop-build`／primary runtime（首次可能下載）。**無模型憑證時會顯示 Welcome 視窗**；這是正常的乾淨測試環境。
- 模型金鑰：可先在啟動前於同一終端設定 `$env:DEEPSEEK_API_KEY = '…'`（launcher 保留非 `DSH_*` 變數），或在測試 Desktop 的 Settings → Models 儲存（寫入隔離的 `DSH_TEST\desktop-home` 憑證）。不要把金鑰寫入 `scripts/`、`AGENTS.md`、`docs/` 或任何提交內容。

### 5.2 查看狀態

```powershell
& .\scripts\status-dsh-test.ps1
```

唯讀顯示：checkout 版本／tag／HEAD／本地修改數、測試所屬 process 數（含 electron）、launcher PID 狀態、renderer CDP 頁面、測試 vs 正式的 `DSH_HOME` 與 Electron userData、測試 profile manifest 依賴／bundles、正式 `DeepSeek Harness` process 數（僅報告，不觸碰）。

### 5.3 停止

```powershell
& .\scripts\stop-dsh-test.ps1
# 若正常關閉需要更久：-GraceSeconds 30
```

只選執行檔路徑或命令列指向 `D:\...\dsh-pote\DSH_TEST\` 的 process。先嘗試 `CloseMainWindow()` 讓視窗關閉（Windows 上正常關閉可能只隱藏到系統匣），最多等 `GraceSeconds`（預設 8 秒）；仍存在時，依程序樹深度由子到父，逐一比對啟動時記錄的 PID 建立時間後才 `Stop-Process -Force`。最後重新快照，確認沒有測試所屬 process 殘留。腳本不刪除 state 檔，之後 status 會顯示 stale；也不碰正式 Desktop、其他 `DSH_TEST` 或未知 process。

### 5.4 程序操作的邊界

- 不要用工作管理員或 `Get-Process electron | Stop-Process` 之類的批次命令清理；那只會誤傷其他環境。請用 `stop-dsh-test.ps1`。
- 測試 Desktop 的 UI 開啟後，可以正常關閉視窗、從系統匣結束或重啟，但若腳本仍回報運行，以 `status` 為準。
- 目前沒有提供 WSL／macOS／Linux 或瀏覽器模式；`start-dsh-test.ps1` 啟動的是 Windows Electron Desktop。

## 6. 安裝被測插件到測試 Desktop profile

目前 `dsh-pote` repo 尚無可安裝的插件 manifest（僅有初始檔案），以下為套件備妥後的專案流程，**插件安裝端到端未納入本次驗證**：

1. 先至少啟動一次測試 Desktop 讓 `profiles\desktop` 初始化，再 `& .\scripts\stop-dsh-test.ps1` 完全停止（Desktop 執行時擁有 profile，不能在運行中安裝）。
2. 在專案根目錄執行：

```powershell
& .\scripts\install-plugin-dsh-test.ps1 -Spec link:<本專案套件的絕對路徑>
# 或直接指定本地目錄／套件規格
& .\scripts\install-plugin-dsh-test.ps1 -Spec <本地目錄或套件規格>

# 查看測試 Desktop profile 已安裝的依賴
& .\scripts\install-plugin-dsh-test.ps1 -List
```

`install-plugin-dsh-test.ps1` 只在沒有測試所屬 process 時執行；它把 `DSH_HOME`、`DSH_DESKTOP_USER_DATA_DIR` 指向本環境，呼叫 `scripts\dsh-desktop-cli.mjs`。該橋接載入 checkout 的 `apps\cli\lib\bin.js`，以官方 Desktop carrier 等價的 `runCli({ manageDesktopProfile: true, packageManager: ... })` 將 `plugin --profile desktop ...` 轉給本地 pnpm；只用 `DSH_TEST\desktop-home\profiles\desktop`，不會改正式 profile。完成後再用 `start-dsh-test.ps1` 啟動載入插件。不要把插件安裝到 `~/.dsh` 或正式 Desktop，也不要以全域 `dsh plugin --profile desktop` 直接管理（正式安裝的 CLI 屬於另一個環境）。

## 7. 重建、升級與維護

- 只重建目前 checkout 的 artifacts：`& .\scripts\build-dsh-test.ps1`（若改了 lockfile／依賴，加 `-Install`）。建置完成後用 `stop-dsh-test.ps1` + `start-dsh-test.ps1` 重新啟動。
- 重新檢查固定版本：`& .\scripts\verify-dsh-test.ps1` 會檢查 `0.3.0-rc.5`、tag、commit、必要 build artifacts 與本地 pnpm 版本。
- 若 checkout HEAD 不符釘選，setup 會拒絕繼續；請先查出誰改了它，不要強制 reset。要乾淨重來時，先停測試 Desktop，再把整個 `DSH_TEST` 以可還原方式移走/回收，重新執行 `setup-dsh-test.ps1`。
- 本 runbook 的版本固定是 DSH `0.3.0-rc.5`。升級必須另經使用者指示，同步修改 `scripts/_dsh-test-env.ps1` 的 tag／commit／version／pnpm 釘選、`setup-dsh-test.ps1` 說明與本文件，再重建、重跑 verify；不要就地 `pnpm update` 或切 tag 隱式升級。
- DSH 原始碼如需本地除錯，修改只留在 ignored 的 `DSH_TEST\src\deepseek-harness`；`verify` 會顯示本地修改數。不要把原始碼修改提交到 `dsh-pote` repo。

## 8. 驗證與已取得證據（2026-12-24）

以下是 2026-12-24 實際執行取得（Node `v24.22.3`、pnpm `11.28.5`）：

| 檢查 | 執行方式 | 實測結果 |
| --- | --- | --- |
| 固定來源版本 | `git describe --tags --exact-match`、`git rev-parse HEAD`、`apps/desktop/package.json` | tag `dsh-v0.3.0-rc.5`；HEAD `42235f1263a2e7bd2e07617d27f498dcbb77a261`；`@deepseek-ai/dsh-root` 與 `@deepseek-ai/dsh-desktop` 皆 `0.3.0-rc.5`；worktree 乾淨 |
| 建置 Desktop artifacts | `& .\scripts\build-dsh-test.ps1 -Install` | exit 0；日誌 `DSH_TEST\logs\build-20261224-112326.log`；產出 `apps\desktop\lib\main.js`、`apps\desktop-host\lib\index.js`、`apps\cli\lib\bin.js` |
| 官方程式建置警告 | build 日誌 | 無 .NET SDK，官方建置略過 `cua-animations`；其餘 8 個 build gates 通過，Desktop shell 建置完成 |
| 啟動 | `& .\scripts\start-dsh-test.ps1` | exit 0、`READY`；Electron 主視窗存在（標題 `DeepSeek Harness`）；帶參數啟動官方 `start:desktop` |
| renderer 就緒 | `http://127.0.0.1:19422/json/list` | 只有 `127.0.0.1:19422` 監聽；page target 包含 `dsh-app://app/`（另有 `renderer/welcome.html` 的 `file://` target） |
| 測試程序 ownership | Electron 執行檔與 `Win32_Process` 快照 | 測試 Desktop 有 5–6 個 electron process（總計 11–12 個 test-owned）；executable 路徑在 `DSH_TEST\src\deepseek-harness\node_modules\.pnpm\...\electron.exe` |
| DSH 狀態隔離 | `verify-dsh-test.ps1`、`status-dsh-test.ps1` | `DSH_HOME=DSH_TEST\desktop-home`，profile manifest `profiles\desktop\package.json` 已初始化（bundles：`dsh-base`、`dsh-web-app`、`dsh-desktop-host`；dependencies 空）；`electron-data` 有 22–24 個項目；與正式 `~/.dsh`、`%APPDATA%\@deepseek-ai\dsh-desktop` 不同 |
| 完整隔離驗收 | `& .\scripts\verify-dsh-test.ps1`（Desktop 運行中） | **17 passed, 0 failed**，exit 0 |
| 重複啟動 | Desktop 運行中再次執行 `start-dsh-test.ps1` | exit 0、`already running: 6 test-owned electron process(es)`，未新增視窗／程序 |
| 呼叫端環境還原 | 同一 PowerShell process 記錄呼叫前後的 `DSH_HOME`、`DSH_PROFILE`、`ELECTRON_RUN_AS_NODE`、`PATH` 與 `DSH_*` 名稱集合後執行 `start-dsh-test.ps1` | 全部還原為呼叫前值；子 Electron 程序仍收到測試環境（由 profile/userData 實際寫入與 renderer ownership 證明） |
| 停止 | `& .\scripts\stop-dsh-test.ps1` | exit 0、`the test Desktop exited cleanly`（約 7.7 秒）；19422／19429／19430 無 listener；測試所屬 process 0 個；正式 Desktop 未被腳本選中 |
| 停止後行為 | 停止後執行 status 與 verify | status 顯示 not running（stale state）；verify 因 5 項執行中檢查 FAIL 而 exit 1，屬設計行為 |
| git 忽略 | `git check-ignore -v DSH_TEST\src\deepseek-harness\package.json`、`git status --short` | 命中 `.gitignore` `/DSH_TEST/`；status 不列 `DSH_TEST` |
| Profile CLI 橋接 | `& .\scripts\install-plugin-dsh-test.ps1 -List`（Desktop 停止時） | exit 0，列印 `profile dependencies: (none)`，未改正式 profile；呼叫端 env 還原 |
| Windows junction `EBUSY` 插曲 | 修正前啟動 console；修正後重跑 `start-dsh-test.ps1` | 曾遇到 Windows `EBUSY ... .desktop-build\development\project...dsh-launch-environment`／`...dsh-package-manifest`（重建 disposable project junction）；確認無測試 process 後重試即 READY。`start-dsh-test.ps1` 現已內建此類錯誤自動重試；修正後正常啟動實測 exit 0（約 70 秒，含官方 runtime 檢查） |

未驗證：實際模型 API 呼叫、插件 `add/remove` 的真正安裝（repo 尚無插件 manifest）、其他 Node 版本、非 Windows 平台、.NET CUA 動畫元件。`DSH_TEST\logs\desktop-dev.out.log` 可能含本機開發 Host 的 process URL/token 與路徑，**日誌與 `desktop-home` 憑證不得外貼或提交**。

常用自檢：

```powershell
& .\scripts\status-dsh-test.ps1
& .\scripts\verify-dsh-test.ps1
git check-ignore -v DSH_TEST\src\deepseek-harness\package.json
git status --short
```

## 9. 排錯

| 徵象 | 原因與處理 |
| --- | --- |
| `missing checkout`／`DSH_TEST is not installed` 類錯誤 | 尚未建立環境：執行 `& .\scripts\setup-dsh-test.ps1`。不要改用全域 DSH 或 `D:\02_zengjunlin\DSH_TEST`。 |
| `Checkout HEAD ... does not match ...` | checkout 不在 `dsh-v0.3.0-rc.5` 釘選 commit。查明變更來源，還原到 tag 或移走 `DSH_TEST` 重建；setup 不會自動 reset。 |
| `missing build artifact`／`desktop did not become ready` | 先執行 `& .\scripts\build-dsh-test.ps1`（首次 `-Install`），再看 `DSH_TEST\logs\build-*.log`；啟動失敗看 `desktop-dev.out.log`／`desktop-dev.err.log`。殘留 process 先 `stop`。 |
| 啟動等待超過 600 秒 | 首次 primary runtime 準備可能很久且需要網路；可加大 `-TimeoutSeconds 900`，並查看 `desktop-dev.out.log`。 |
| 啟動時出現 `EBUSY ... symlink ... .desktop-build\development\project...` | 官方 `start:desktop` 重建 disposable project 的 junction 時偶發 Windows 檔案鎖。`start-dsh-test.ps1` 已會自動等待重試（預設 4 次）；若重試仍失敗，先 `stop-dsh-test.ps1` 確認沒有測試 process，再重新執行 `start-dsh-test.ps1`。不要手動清空 checkout 或刪除正式資料。 |
| 埠 19422／19429／19430 被佔用 | 先 `Get-NetTCPConnection -State Listen -LocalPort 19422,19429,19430` 查明擁有者；只停自己的測試 process 或關閉佔用服務，不要殺未知 process，也不要改去共用別人的埠。 |
| 視窗關掉但 process 仍在 | Windows 關閉視窗可能只隱藏到系統匣；使用 `& .\scripts\stop-dsh-test.ps1`。不要按名稱批次終止。 |
| `verify-dsh-test.ps1` 在未啟動時 FAIL | 它是運行狀態驗收：先 `start-dsh-test.ps1`，等到 READY 再 verify；唯讀查詢可用 `status-dsh-test.ps1`。 |
| 模型呼叫 401/403 或沒有模型 | 隔離 home 不會讀正式 `~/.dsh` 憑證。用環境變數或測試 Desktop 的 Settings → Models 設定金鑰；本流程未驗證實際模型呼叫。 |
| `install-plugin-dsh-test.ps1` 說 desktop 正在運行 | 先 `stop-dsh-test.ps1`；profile 尚未初始化則先 start、stop 一次。 |
| 安裝插件失敗／pnpm 找不到 | 確認使用專案腳本且 `DSH_TEST\tools` 存在（重跑 setup）。插件必須有正確 bundle manifest，錯誤訊息依 pnpm 為準；目前插件安裝流程尚未端到端驗證。 |
| 想刪掉或重設環境 | 先 `stop-dsh-test.ps1`；把 `DSH_TEST` 整個目錄以可還原方式移走（或資源回收桶），再執行 setup。不要刪除正式 `~/.dsh` 或別人的 `DSH_TEST`。 |

## 10. 已知限制

- 隔離範圍是專案路徑與 DSH/Electron 狀態，不是惡意程式碼或 OS 檔案沙箱；插件權限即使用者權限。
- `DSH_TEST` 全目錄 git-ignored；git 不會追蹤或備份其中任何腳本狀態、build 輸出、sessions、憑證或原始碼修改。
- 目前僅支援 Windows Electron Desktop 開發；不含正式簽章打包、安裝程式、自動更新或發佈流程。
- 本機無 .NET SDK，官方 build 略過 CUA 動畫原生元件；不影響基本 Desktop/plugin 測試，但需要該 UI 元件時要另外安裝 SDK 並建置。
- 已驗證 CLI/Managed profile/Desktop 啟動；實際模型呼叫與插件安裝待插件 manifest 具備後另測。
