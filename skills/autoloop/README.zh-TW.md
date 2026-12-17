[English](README.md) | 繁體中文

# autoloop — 自動開發 loop

讓 Claude Code 在一個 repo 裡一輪一輪自己開發：每輪開一個獨立的無頭工作者做一個切片，要人決定的事分流出來，不停下整個 loop。

## 子指令

| 子指令 | 做什麼 |
|---|---|
| `/autoloop init` | 把 repo 準備好：新 repo 從零建 harness（指令檔、PLAN/STATUS/NEEDS-USER、驗收清單、子代理、settings）；已有 harness 的瘦身指令檔。再寫允許規則、ignore、這個 repo 的 loop 設定 `.autoloop.json`（追蹤）與這台機器的安裝狀態 `.autoloop/install.json`（不追蹤）。每個 repo 做一次，skill 重新安裝後再做一次 |
| `/autoloop run` | 本 session 當主迴圈：每輪直接呼叫 skill 的 `run-round.sh` 開一個獨立的 `claude -p` 工作者（NEEDS-USER 有 OPEN 就開決策輪，否則開實作輪），清理、留一行摘要、再開下一輪；要人決定的事由決策輪分流（標出擋住哪些項目），loop 先做不受影響的項目，等你的事顯示在標題與通知；只有全部被擋、有未提交的半成品或上下文超標時才停下 |
| `/autoloop resolve` | loop 停下或有事等你時，另開 session 叫它：講清楚為什麼停、要決定什麼、每個選項的後果與建議；你拍板後，等兩輪之間的空檔（期間主 session 不開新的一輪）照 supervisor 流程把決定寫進 repo，主 session 隨即自己繼續。loop 跑著時要插需求、核准或擱置提案，也都經由它。只寫純文件；模型比對決策輪的設定 |
| `/autoloop audit` | 想知道架構本身有沒有選錯時（milestone、方向感覺不對）手動叫：不讀開發者的設計推理，從需求、約束、程式碼與依賴重新判斷，報告寫在 `.autoloop/audit/`，結論只寫成提案，要採納的再帶到 `resolve`。只讀；模型比對決策輪的設定 |

另外兩個不用叫的功能：
- **里程碑驗收**：PLAN 項目標了 `- 里程碑：<名稱>｜完成後：驗收`，那一項做完後主 session 自動開一輪驗收：只拿規格與你的決定，像使用者一樣操作成品，再對照 PLAN 找出驗收條件漏掉的，結果寫成報告與提案。
- **模式**：`.autoloop.json` 的 `LOOP_PROFILE=strict`（嚴謹，正式開發）或 `explore`（探索，實驗與原型）。探索模式只省每一輪的品質手續（gate 只跑最快一級、判準只寫一行等），單一 writer、STOP、停滯偵測這些安全機制不變。

## 兩條讓 loop 不跑偏的規則

- **代理發現的新工作只能提案**：寫進切片記錄與等你清單的 `[核准]` 行，你核准才進 PLAN。提案一直留在清單直到你處理，放太久只會標成逾期、不會自動移走；init 時可改成不需核准。
- **提議要可證偽**：驗收條件、方案、提案都附「達成判準／沒達到長什麼樣」與「最可能錯在哪」，寫不出「沒達到」的只能當記錄。

主 session 摘要帶最近切片的產品／非產品比例，連續三個非產品切片會提醒一次。

## 安裝位置與版本核對

所有執行檔（輪次啟動器、prompt、上下文計算、版本、平台轉接檔與規格）都在 `skills/autoloop/assets/`，你的 repo 裡不放任何腳本。skill 可以裝在使用者層（`~/.claude/skills/`，`npx skills add -g`）或 repo 層（`<repo>/.claude/skills/`，不加 `-g`），`init` 會把找到的那個路徑寫進 `.autoloop/install.json` 和允許規則。

`/autoloop run` 開場要求 `.autoloop/install.json` 的版號與 build 都和裝好的 skill 相同，不符就只提示重跑 `/autoloop init`，不自動改。所以每次重新安裝後，正在跑的 loop 會在這輪結束後自己停，各 repo 重跑 `/autoloop init` 才能繼續。

## 前提與限制

- **只支援 Claude Code 在 macOS 上**。執行器只用系統內建的 `bash`（macOS 內建的 3.2 即可）與 `perl`，不必另外安裝工具。Linux 的轉接寫好了但還沒驗證；原生 Windows 與其他 agent（Codex）在計畫中，見 [TODO.md](../../TODO.md)。
- **工作者是獨立的 Claude Code CLI 程序**，要另外安裝並登入：`curl -fsSL https://claude.ai/install.sh | bash`，然後執行 `claude` 登入。從 Claude 桌面 app 開的工作者預設扣訂閱、不用 `ANTHROPIC_API_KEY`；要扣金鑰就在 init 選 `LOOP_WORKER_AUTH=api-key`，每輪摘要會寫出實際扣哪一邊。
- **不指定模型**：`assets/init.md` 描述每個角色（init、run 主 session、實作輪、決策輪）做什麼、需要什麼能力。`/autoloop init` 開場查平台官方的模型與強度說明，列出建議組合，讓你選實作輪、決策輪與 run 主 session 的模型與強度（也可自己輸入），寫進 repo 的 `.autoloop.json`（`LOOP_MODEL_*`、`LOOP_EFFORT_*`）。run 開場會比對主 session 是否和設定一致，不符時讓你確認。
- **設定**：逾時、預算、殘留程序名單、上下文門檻、通知指令也都是 `LOOP_*` 設定。repo 的規則放 `.autoloop.json`（追蹤），只屬於這台機器的放 `.autoloop/local.json`（不追蹤），環境變數蓋過兩者。`bash <assets>/run-round.sh settings` 列出每一項目前的值與來源，說明在 `assets/init.md` 與 `assets/RUNNER.md`。
- **同一台機器跑多個 repo**：實作輪會自動排隊（`~/.cache/autoloop` 的整機槽位，flock 實作，程序死了自動釋放）。預設共用（各 repo 的實作輪並行）；驗收含效能量測之類對負載敏感檢查的項目在 PLAN 標題標 `[獨占]`（或加欄位 `- 獨占：是`），那一輪整機只跑它；要用同機別的 repo 也會用的裝置（實機手機、模擬器）的項目標 `[獨占:手機]`（或欄位 `- 獨占：手機`），只鎖那個裝置，整機照樣共用。`/autoloop init` 會找出這些項目建議加標記，不必設定任何環境變數（`LOOP_QUEUE_MODE=off` 可讓一個 repo 不排）。決策輪不排。
- **平台轉接**：執行器（`run-round.sh`）是不分平台的核心；工作者用哪個 agent、跑在哪個作業系統，由 `assets/agents/<名>.sh`、`assets/os/<名>.sh` 兩種轉接檔決定，互動 session 的工具對照在 `assets/hosts/<名>.md`。目前只有 Claude Code 與 POSIX（驗證過的只有 macOS）；加平台照 `assets/RUNNER.md` 第 0 節的函式契約寫轉接檔、跑它的驗收清單。設定 `LOOP_AGENT_IMPLEMENT`／`LOOP_AGENT_DECIDE` 選 agent。
- **桌面 app 以外**的環境少了標題、側欄藍點與手機推播，其餘相同（`assets/run.md` 內有降級規則）。

## 更新

重新安裝（見[根目錄 README](../../README.zh-TW.md#安裝)），然後在每個 repo 重跑 `/autoloop init`。各版本的改動見 [CHANGELOG.md](../../CHANGELOG.md)。
