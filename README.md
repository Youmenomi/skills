# skills

Agent Skills（`SKILL.md` 格式）的集合。目前以 Claude Code 為主，結構與 [Agent Skills](https://agentskills.io) 開放規格相容，之後可逐個 skill 標記支援其他工具。

## 安裝

用 [skills CLI](https://github.com/vercel-labs/skills)，會列出 skill 讓你勾選、並選擇裝到哪些 agent：

```bash
npx skills add Youmenomi/skills -g
```

沒有 Node 的環境，或只想裝到 Claude Code：

```bash
git clone https://github.com/Youmenomi/skills.git && cd skills && ./install.sh
```

兩種方式都會把 `skills/<name>/` 複製到 `~/.claude/skills/<name>/`。更新就是再跑一次。

## 目前的 skill

### autoloop — 自動開發 loop

一個 skill 四個子指令：

| 子指令 | 做什麼 |
|---|---|
| `/autoloop init` | 把 repo 準備好：新 repo 從零建 harness（指令檔、PLAN/STATUS/NEEDS-USER、驗收清單、子代理、settings）；已有 harness 的瘦身指令檔。再寫允許規則、ignore、這個 repo 的 loop 設定 `.autoloop.json`（追蹤）與這台機器的安裝狀態 `.autoloop/install.json`（不追蹤）。每個 repo 做一次，skill 升版後再做一次 |
| `/autoloop run` | 本 session 當主迴圈：每輪直接呼叫 skill 的 `run-round.sh` 開一個獨立的 `claude -p` 工作者（NEEDS-USER 有 OPEN 就開決策輪，否則開實作輪），清理、留一行摘要、再開下一輪；要人決定的事由決策輪分流（標出擋住哪些項目），loop 先做不受影響的項目，等你的事顯示在標題與通知；只有全部被擋、有未提交的半成品或上下文超標時才停下 |
| `/autoloop resolve` | loop 停下或有事等你時，另開 session 叫它：講清楚為什麼停、要決定什麼、每個選項的後果與建議；你拍板後，等兩輪之間的空檔（期間主 session 不開新的一輪）照 supervisor 流程把決定寫進 repo，主 session 隨即自己繼續。只寫純文件；模型比對決策輪的設定 |
| `/autoloop audit` | 想知道架構本身有沒有選錯時（milestone、方向感覺不對）手動叫：不讀開發者的設計推理，從需求、約束、程式碼與依賴重新判斷，報告寫在 `.autoloop/audit/`，結論只寫成提案，要採納的再帶到 `resolve`。只讀；模型比對決策輪的設定 |

兩條讓 loop 不跑偏的規則：**代理發現的新工作只能提案**，寫進切片記錄與等你清單的 `[核准]` 行，你核准才進 PLAN（一直留在清單直到你處理，放太久只會標成逾期、不會自動移走；init 時可改成不需核准）；**提議要可證偽**，驗收條件、方案、提案都附「達成判準／沒達到長什麼樣」與「最可能錯在哪」，寫不出「沒達到」的只能當記錄。主 session 摘要帶最近切片的產品／非產品比例，連續三個非產品切片會提醒一次。

所有執行檔（輪次啟動器、prompt、上下文計算、版本、平台轉接檔與規格）都在 `skills/autoloop/assets/`，repo 裡不放任何腳本。skill 可以裝在使用者層（`~/.claude/skills/`，`npx skills add -g`）或 repo 層（`<repo>/.claude/skills/`，不加 `-g`），`init` 會把找到的那個路徑寫進 `.autoloop/install.json` 和允許規則。`/autoloop run` 開場要求 `.autoloop/install.json` 的版號與 build 都和裝好的 skill 相同，不符就只提示重跑 `/autoloop init`，不自動改。

前提與限制：
- **只支援 Claude Code 在 macOS 上**。執行器只用系統內建的 `bash`（macOS 內建的 3.2 即可）與 `perl`，不必另外安裝工具。Linux 的轉接寫好了但還沒驗證；原生 Windows 與其他 agent（Codex）在計畫中，見 `TODO.md`。
- 工作者是獨立的 Claude Code CLI 程序，要另外安裝並登入：`curl -fsSL https://claude.ai/install.sh | bash`，然後執行 `claude` 登入。從 Claude 桌面 app 開的工作者預設扣訂閱、不用 `ANTHROPIC_API_KEY`；要扣金鑰就在 init 選 `LOOP_WORKER_AUTH=api-key`，每輪摘要會寫出實際扣哪一邊。
- 不指定模型：`assets/init.md` 描述每個角色（init、run 主 session、實作輪、決策輪）做什麼、需要什麼能力，`/autoloop init` 開場查平台官方的模型與強度說明，列出建議組合，讓你選實作輪、決策輪與 run 主 session 的模型與強度（也可自己輸入），寫進 repo 的 `.autoloop.json`（`LOOP_MODEL_*`、`LOOP_EFFORT_*`）。run 開場會比對主 session 是否和設定一致，不符時讓你確認。逾時、預算、殘留程序名單、上下文門檻、通知指令也都是 `LOOP_*` 設定：repo 的規則放 `.autoloop.json`（追蹤），只屬於這台機器的放 `.autoloop/local.json`（不追蹤），環境變數蓋過兩者；`bash <assets>/run-round.sh settings` 列出每一項目前的值與來源，說明在 `assets/init.md` 與 `assets/RUNNER.md`。
- 同一台機器上跑多個 repo 的 loop：實作輪會自動排隊（`~/.cache/autoloop` 的整機槽位，flock 實作，程序死了自動釋放）。預設共用（各 repo 的實作輪並行）；驗收含效能量測之類對負載敏感檢查的項目在 PLAN 標題標 `[獨占]`（或加欄位 `- 獨占：是`），那一輪整機只跑它，其他 repo 的實作輪等它做完才開始；要用同機別的 repo 也會用的裝置（實機手機、模擬器）的項目標 `[獨占:手機]`（或欄位 `- 獨占：手機`），只鎖那個裝置、各裝置各自排隊，整機照樣共用。`/autoloop init` 會找出這些項目建議加標記。不必設定任何環境變數（`LOOP_QUEUE_MODE=off` 可讓一個 repo 不排）。決策輪不排。
- 執行器（`run-round.sh`）是不分平台的核心；工作者用哪個 agent、跑在哪個作業系統，由 `assets/agents/<名>.sh`、`assets/os/<名>.sh` 兩種轉接檔決定，互動 session 的工具對照在 `assets/hosts/<名>.md`。目前只有 Claude Code 與 POSIX（驗證過的只有 macOS）；加平台照 `assets/RUNNER.md` 第 0 節的函式契約寫轉接檔、跑它的驗收清單。設定 `LOOP_AGENT_IMPLEMENT`／`LOOP_AGENT_DECIDE` 選 agent。
- 桌面 app 以外的環境少了標題、側欄藍點與手機推播，其餘相同（`assets/run.md` 內有降級規則）。

## 結構

```
skills/<name>/SKILL.md      每個 skill 一個資料夾，assets/ 跟著 skill 走
tests/<skill>/              測試床與情境清單（autoloop 的是一個迷你 harness）
changes/                    待發布的 change 檔（type: patch|minor|major）
tools/check.sh              frontmatter、版本、change 檔、語法、核心不綁平台的檢查（CI 每次 push 跑）
tools/release.sh            本機發布：跑全部腳本層測試、升版、CHANGELOG、tag、fast-forward main
tests/loop/run-all.sh       全部腳本層測試（假 claude，不發請求；release.sh 與 CI 都跑它）
install.sh                  複製到 ~/.claude/skills/
```

## 改動與升版

- 日常改動在 `dev` 分支。改了 `skills/` 任何檔，就在 `changes/` 放一個 `<slug>.md`，檔頭 `type: patch|minor|major`，接一行說明（`tools/check.sh` 會要求）。只改文件、tests、tools 不需要。
- 版本是 semver，單一來源 `skills/autoloop/assets/VERSION`：**patch** 修復、**minor** 功能、**major** 不相容。開發期維持 `0.0.0`，本機改動**不升版**。
- 本機安裝的識別是 `BUILD`：`install.sh` 把 `git describe` 加時間戳寫進裝好的 `assets/BUILD`，`/autoloop init` 記進每個 repo 的 `.autoloop/install.json`（不追蹤，重裝後重跑 init 不產生 commit），`run-round.sh` 要求 `version` 與 `build` 都相同才開輪。所以每次 `./install.sh` 之後，正在跑的 loop 會在這輪結束後自己停，各 repo 重跑 `/autoloop init` 才能繼續。
- 發布在本機做，由負責人決定時機：**發布前**先依 `tests/loop/CASES.md` 的分層表在沙盒用真的工作者跑過，把跑過的情境編號寫進 change 檔的 `tested:`（`release.sh` 沒看到就拒絕）。然後在 `dev` 上跑 `tools/release.sh`：先跑全部腳本層測試（`tests/loop/run-all.sh`，沒過就不發布），再取最高的 type 升版、合併 `changes/` 進 CHANGELOG、commit、打 tag `autoloop-vX.Y.Z`、fast-forward `main`（`dev` 只用 fast-forward 合進 `main`），最後自己 `git push origin dev main --follow-tags`。**main 永遠是已發布狀態**，CI 會擋 main 上殘留的 change 檔。
- 使用者更新：重新安裝，然後在每個 repo 重跑 `/autoloop init`（任何版本都要，`.autoloop/install.json` 的版號必須完全相同）。
- CI（GitHub Actions）每次 push 與 PR 跑兩件事：Linux 上的 `tools/check.sh`，以及 macOS 上的全部腳本層測試（`tests/loop/run-all.sh`）。CI 不發布。
