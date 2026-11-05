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

一個 skill 三個子指令：

| 子指令 | 做什麼 |
|---|---|
| `/autoloop init` | 把 repo 準備好：新 repo 從零建 harness（指令檔、PLAN/STATUS/NEEDS-USER、驗收清單、子代理、settings）；已有 harness 的瘦身指令檔。再寫允許規則、ignore 與版本標記 `.claude/autoloop.json`。每個 repo 做一次，skill 升版後再做一次 |
| `/autoloop run` | 本 session 當主迴圈：每輪直接呼叫 skill 的 `run-round.sh` 開一個獨立的 `claude -p` 工作者（NEEDS-USER 有 OPEN 就開決策輪，否則開實作輪），清理、留一行摘要、再開下一輪；要人決定的事由決策輪分流（標出擋住哪些項目），loop 先做不受影響的項目，等你的事顯示在標題與通知；只有全部被擋、有未提交的半成品或上下文超標時才停下 |
| `/autoloop resolve` | loop 停下或有事等你時，另開 session 叫它：講清楚為什麼停、要決定什麼、每個選項的後果與建議；你拍板後，等兩輪之間的空檔（期間主 session 不開新的一輪）照 supervisor 流程把決定寫進 repo，主 session 隨即自己繼續。只寫純文件；模型比對決策輪的設定 |
| `/autoloop audit` | 想知道架構本身有沒有選錯時（milestone、方向感覺不對）手動叫：不讀開發者的設計推理，從需求、約束、程式碼與依賴重新判斷，報告寫在 `.autoloop/audit/`，結論只寫成提案，要採納的再帶到 `resolve`。只讀；模型比對決策輪的設定 |

兩條讓 loop 不跑偏的規則（autoloop 與 claudeloop 共用）：**代理發現的新工作只能提案**，寫進切片記錄與等你清單的 `[核准]` 行，你核准才進 PLAN（放太久自動擱置；init 時可改成不需核准）；**提議要可證偽**，驗收條件、方案、提案都附「達成判準／沒達到長什麼樣」與「最可能錯在哪」，寫不出「沒達到」的只能當記錄。主 session 摘要帶最近切片的產品／非產品比例，連續三個非產品切片會提醒一次。

所有執行檔（輪次啟動器、兩個 prompt、上下文計算、版本、給其他平台的執行器規格）都在 `skills/autoloop/assets/`，repo 裡不放任何腳本。skill 可以裝在使用者層（`~/.claude/skills/`，`npx skills add -g`）或 repo 層（`<repo>/.claude/skills/`，不加 `-g`），`init` 會把找到的那個路徑寫進 `.claude/autoloop.json` 和允許規則。`/autoloop run` 開場要求 `.claude/autoloop.json` 的版號和 skill 的 `VERSION` 完全相同，不符就只提示重跑 `/autoloop init`，不自動改。

前提與限制：
- macOS 或 Linux（原生 Windows 不支援，請用 WSL）；只用到系統內建的 `bash` 與 `perl`，不必另外安裝工具。
- 工作者是獨立的 Claude Code CLI 程序，要另外安裝並登入：`curl -fsSL https://claude.ai/install.sh | bash`，然後執行 `claude` 登入。
- 不指定模型：`assets/init.md` 描述每個角色（init、run 主 session、實作輪、決策輪）做什麼、需要什麼能力，`/autoloop init` 開場查平台官方的模型與強度說明，列出建議組合，讓你選實作輪、決策輪與 run 主 session 的模型與強度（也可自己輸入），寫進 repo 的 `.claude/settings.json` `env`（`LOOP_MODEL_*`、`LOOP_EFFORT_*`）。run 開場會比對主 session 是否和設定一致，不符時讓你確認。逾時、預算、殘留程序名單、上下文視窗、通知指令也都是 `LOOP_*` 環境變數，見 SKILL.md。
- 同一台機器上跑多個 repo 的 loop：實作輪會自動排隊（`~/.cache/autoloop` 的整機槽位，flock 實作，程序死了自動釋放）。預設共用（各 repo 的實作輪並行）；驗收含效能量測之類對負載敏感檢查的項目在 PLAN 標題標 `[獨占]`（或加欄位 `- 獨占：是`），那一輪整機只跑它，其他 repo 的實作輪等它做完才開始；要用同機別的 repo 也會用的裝置（實機手機、模擬器）的項目標 `[獨占:手機]`（或欄位 `- 獨占：手機`），只鎖那個裝置、各裝置各自排隊，整機照樣共用。`/autoloop init` 會找出這些項目建議加標記。不必設定任何環境變數（`LOOP_QUEUE_MODE=off` 可讓一個 repo 不排）。決策輪不排。
- 執行器（`run-round.sh`）與主迴圈依賴 Claude Code。其他平台：`skills/autoloop/assets/RUNNER.md` 寫明執行器必須保證的行為與驗收清單，init 會請該平台的 AI 依它寫出自己的執行器。
- 桌面 app 以外的環境少了標題、側欄藍點與手機推播，其餘相同（`assets/run.md` 內有降級規則）。

### claudeloop — 自動開發 loop，桌面 app 版（試作中）

autoloop 的後繼，只支援 Claude 桌面 app 的 Code tab。差別在於工作者不是 `claude -p` 程序，而是主 session 開場用 `start_session` 開好的兩個長命 session（工作者、顧問），每輪先 `clear_session` 洗成空白對話再用 `SendMessage` 派工，所以背景 gate 不會被丟掉、卡權限看得到、側欄固定三張卡；主 session 就是你的窗口，問狀況、插需求、回答問題、停或繼續都在同一個 session 說。（app 只允許在你親口說話的回合開 session，所以不能每輪開新的，換代也要你開新 session。）

| 子指令 | 做什麼 |
|---|---|
| `/claudeloop init` | 和 autoloop 的 init 同構：建或瘦身 harness、選三個角色（工作者、顧問、主 session）的模型、寫允許規則、ignore 與 `.claude/claudeloop.json`。可以直接在 autoloop 的 repo 上跑，兩邊的標記互不影響 |
| `/claudeloop run` | 主 session 每輪 `loop.sh check` 挑角色（NEEDS-USER 有沒分流的 OPEN 就開顧問，否則開工作者做 PLAN 最上面可做的一項）、`start_session` 開 session、背景跑 `loop.sh watch` 當看門狗、收一行 `LOOP-STATUS`、留一行摘要；顧問把要你決定的事寫成簡報，主 session 照貼、問你、在輪間寫入；上下文到門檻就開下一代主 session 交棒 |

和 autoloop 的機制差異：沒有 hold、parked、round.pid 與 STOP 的 by 協定，主 session 是唯一的輪間寫入者；停滯偵測與 token 上限在 `loop.sh watch`（看 `claude agents --json`、transcript mtime、子程序 CPU）；回合結束不等於做完，主 session 只認最後回覆的 `LOOP-STATUS` 行。PLAN 項目多了可選的 `- 前置：` 與 `- 獨占：`，第一期單工作者，第二期平行。驗證清單在 `tests/claudeloop/CASES.md`。

## 結構

```
skills/<name>/SKILL.md      每個 skill 一個資料夾，assets/ 跟著 skill 走
tests/<skill>/              測試床與情境清單（autoloop 的是一個迷你 harness）
changes/                    待發布的 change 檔（type: patch|minor|major）
tools/check.sh              frontmatter、版本、change 檔檢查（CI 也跑它）
tools/release.sh            升版、CHANGELOG、tag、fast-forward main
install.sh                  複製到 ~/.claude/skills/
```

## 改動與升版

- 日常改動在 `dev` 分支。改了 `skills/` 任何檔，就在 `changes/` 放一個 `<slug>.md`，檔頭 `type: patch|minor|major`，接一行說明（`tools/check.sh` 會要求）。只改文件、tests、tools 不需要。
- 版本是 semver，單一來源 `skills/autoloop/assets/VERSION`：**patch** 修復、**minor** 功能、**major** 不相容。開發期維持 `0.0.0`，本機改動**不升版**。
- 本機安裝的識別是 `BUILD`：`install.sh` 把 `git describe` 加時間戳寫進裝好的 `assets/BUILD`，`/autoloop init` 記進每個 repo 的 `.claude/autoloop.json`，`run-round.sh` 要求 `version` 與 `build` 都相同才開輪。所以每次 `./install.sh` 之後，正在跑的 loop 會在這輪結束後自己停，各 repo 重跑 `/autoloop init` 才能繼續。
- 發布：由 CI 跑 `tools/release.sh`（取最高的 type 升版、合併 `changes/` 進 CHANGELOG、commit、打 tag `autoloop-vX.Y.Z`、fast-forward `main`）。CI 的發布流程接好之前，只有負責人決定要發布時才在本機跑它；開發期不跑，版號不動。**發布前**先依 `tests/loop/CASES.md` 的分層表跑測試床，把跑過的情境編號寫進 change 檔的 `tested:`（`release.sh` 沒看到就拒絕）。**main 永遠是已發布狀態**，CI 會擋 main 上殘留的 change 檔。
- 使用者更新：重新安裝，然後在每個 repo 重跑 `/autoloop init`（任何版本都要，`.claude/autoloop.json` 的版號必須完全相同）。
- CI（GitHub Actions）每次 push 跑 `tools/check.sh`。
