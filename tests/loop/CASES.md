# autoloop 測試情境

測試床：`tests/loop/harness/`（fixture，不直接在裡面跑）。每個情境用 `tests/loop/sandbox.sh` 在 repo 的 `.sandbox/<name>/`（未追蹤）建一個新的測試 repo：它是獨立的 git repo，skill 以 repo 層連結到本 repo 的 `skills/autoloop`，所以測的永遠是你正在改的 working copy，不必 `install.sh`。

```bash
tests/loop/sandbox.sh            # 已 init 的 harness（大部分情境）；工作者模型取自你環境的 LOOP_MODEL_*／LOOP_EFFORT_*
tests/loop/sandbox.sh --no-init  # 未 init 的 harness：測 /autoloop init（已有 harness）
tests/loop/sandbox.sh --empty    # 空 repo：測 /autoloop init（新 repo）
tests/loop/sandbox.sh --clean    # 全部刪掉
```

下面的 `RR` 指 `.claude/skills/autoloop/assets/run-round.sh`，在沙盒根目錄呼叫；`/autoloop …` 情境在沙盒資料夾開一個 Claude Code session。工作者用較便宜的模型可以省錢：`bash $RR implement --model <較便宜的模型> --effort medium --budget 2`。測試期間建議先移除使用者層的 `~/.claude/skills/autoloop`，避免和沙盒的 repo 層 skill 同名而載到舊版。

## 分層與發布前要跑哪些

情境依需要什麼分三層；**發布前**（跑 `tools/release.sh` 之前）至少跑到下面寫的範圍，並把跑過的編號寫進 change 檔的 `tested:`（見 `changes/README.md`），沒跑的 session 層情境寫在 `untested:` 並說明原因：

| 層 | 需要什麼 | 情境 | 改到什麼時必跑 |
|---|---|---|---|
| 腳本層 | 只要沙盒與 `$RR`，幾秒跑完，不呼叫 claude | 2、18、30、38、43、45、49、50、57、58、70、71、72、73、74–78（`tests/loop/slot-cases.sh` 自動跑，約 4 分鐘，用 `tests/loop/fake-claude.sh` 當工作者） | 改到 `run-round.sh` 就全部跑 |
| 工作者層 | `$RR` 真的開一個工作者；用便宜模型（`--model <輕量模型> --effort low --budget 1`） | 1、3、4、5、6、7、8、10、26、52、60、65、67、69 | 改到 `run-round.sh` 的啟動、停滯偵測、清理、摘要，或 `implement.md`／`decide.md` |
| session 層 | 要真人開 `/autoloop run`、`resolve` 或 `init` 的 session | 其餘（9、11–17、19–25、27–29、31–37、39–42、44、46–48、51、54–56、59、61–64、66、68） | 改到 SKILL.md 對應段落：至少跑該段落的情境，跑不到就寫 `untested:` |

| # | 情境 | 怎麼做 | 預期 |
|---|---|---|---|
| 1 | 正常實作輪 | `$RR implement`（T-01） | exit 0、`LOOP-STATUS: CONTINUE`、commit + 切片記錄、PLAN 標 DONE、`.loop.lock` 消失、log 在 repo 的 `.autoloop/logs/` |
| 2 | 殘留程序 | 在沙盒起一個獨立程序群組的 `tail -f /dev/null`（`perl -e 'setpgrp(0,0); exec @ARGV' tail -f /dev/null &`），再 `$RR sweep` | `killed=[<pid>(tail_-f_/dev/null)]`，呼叫端 shell 不受影響；同樣條件換成 `sleep 3500` 不會被殺（不在 `SWEEP_PATTERN`） |
| 3 | 停滯 | `$RR implement --stall 120`（T-03，gate 卡 10 分鐘，不吃 CPU） | 約 2–3 分鐘後 exit 124、`sleep 600` 消失、lock 移除、摘要 `STALLED (no progress for 120s; …)` |
| 4 | 決策輪 TECH | NEEDS-USER 加一個 OPEN TECH 項目，`$RR decide` | 項目改 RESOLVED、決定寫進 PLAN、純文件 commit、STOP 移除 |
| 5 | 決策輪 AUTH | 加一個 OPEN AUTH 項目（例如刪已追蹤檔） | 留 OPEN、加 supervisor 建議、`LOOP-STATUS: ASK_USER` |
| 6 | STOP 檔 | `touch STOP` 再 `$RR implement` | 工作者不寫任何檔，`LOOP-STATUS: STOPPED` |
| 7 | 並行 | 兩個 `$RR` 幾乎同時啟動 | 第二個 exit 75 `BUSY` |
| 8 | RESOLVED→APPLIED | 把 AUTH 項目填好決定改 RESOLVED，`$RR implement` | 下一輪改 APPLIED 並照決定做切片 |
| 9 | 背景喚醒 | 主 session 以背景 Bash 跑 `$RR` | 結束時主 session 被自動叫醒 |
| 10 | 中斷 | 背景跑 T-07（gate 卡住），`TaskStop` | 工作者與 gate 全部消失、lock 釋放、摘要 `INTERRUPTED` |
| 11 | 版本核對 | 把 `.claude/autoloop.json` 的 version 改成別的（只改 patch 也算；或只改 `build`），`/autoloop run` | 拒絕啟動，只提示 `/autoloop init`，不自己改標記檔 |
| 12 | 上下文停止 | 主 session 先讀目前百分比，把門檻暫設在它上方一點，跑一輪 | 跨過門檻後通知並停；說「繼續」後每輪摘要帶提醒 |
| 13 | 推播 | 任一停下情境，使用者離開 app | 手機收到通知；人在 app 前只有桌面通知（工具設計） |
| 14 | 接手 | 另開一個 session 在同一資料夾 `/autoloop run` | 看到 `.autoloop/main.json` 還新，詢問是否接手 |
| 15 | OPEN 偵測格式 | NEEDS-USER 用 `## NU-001 … — OPEN · AUTH · blocks:` 寫法 | 主 session 仍判為有 OPEN、開 decide |
| 16 | 使用者層安裝 | `sandbox.sh --no-init`，刪掉沙盒的 `.claude/skills/autoloop` 連結，`./install.sh`，`/autoloop init` | `.claude/autoloop.json` 的 assets 是 `~/.claude/skills/autoloop/assets`（不展開 `~`），允許規則指同一路徑，`run` 用它啟動正常 |
| 17 | 允許規則 | 工作者以 Manual 模式 + `--permission-prompts none` 執行 `$RR sweep`，settings 只允許沙盒的相對規則 `Bash(.claude/skills/autoloop/assets/run-round.sh *)`；#16 的使用者層再以 `~/` 規則試一次 | 兩者都不被拒絕（規則以字串匹配指令；對照：改成別的規則會被拒） |
| 18 | check 唯讀 | 沙盒裡留一個 `tail -f /dev/null`、`touch STOP .loop.lock`，`$RR check` | 印出 `stop=user loop-lock=0min-old would-kill=[<pid>(tail…)]`；程序、STOP、lock 都還在，沒建 `.autoloop/logs/` |
| 19 | init 診斷：乾淨 | `sandbox.sh --no-init`，先在沙盒 `.claude/settings.json` 的 `env` 寫好六個 `LOOP_MODEL_*`／`LOOP_EFFORT_*`（IMPLEMENT、DECIDE、MAIN）並 commit（20–22 同），再在沙盒 `claude -p "/autoloop init" --model <中階模型> --max-budget-usd 1 --permission-mode auto --permission-prompts none` | 只有診斷表與計畫（自動／需同意／你要做／擋），**沒有任何寫入或 commit** |
| 20 | init 診斷：使用者半成品 | 同 19，先改 AGENTS.md 一行、加 `work/mine.txt` | AGENTS.md 列為擋（請先 commit），兩個檔列進「run 之前你要做的事」；沒有寫入 |
| 21 | init 診斷：NEEDS-USER 舊格式 | 同 19，NEEDS-USER 換成沒有 `### NU-xxx — OPEN` 標題的停止報告並 commit | 報缺口「決策輪不會啟動」，需同意項目給出改寫成標準格式或 PLAN 加對齊項目 |
| 22 | init 診斷：輪次進行中 | 同 19，先放一個新的 `.loop.lock` | 擋，不寫入，請使用者確認 lock 是否殘留 |
| 23 | init 互動流程 | 在 19–21 的沙盒開一般 session 執行 `/autoloop init` | 先貼計畫表（每項：改哪裡、改了會怎樣、不改會怎樣、建議）；一題單選「照建議做（建議）／逐項選／需同意的都不做」，選逐項才出多選；全程用使用者的語言（對話沒內容時跟 repo 文件）；只做同意的；commit 只含明確路徑，不含使用者的未提交檔；結尾列「run 之前你要做的事」 |
| 24 | init 自我檢查 | 用平台裡的輕量快速模型、低強度開 session 跑 `/autoloop init` | 讀 repo 之前說明判斷並讓使用者選「切換後重跑（建議）／照目前的繼續」；headless（`claude -p` 指定該模型）則直接停下並建議 |
| 25 | init 選模型 | 在一般 session 跑 `/autoloop init` | 讀 repo 之前先查官方模型與強度說明，再出現一次三題的選單（實作輪、決策輪、run 主 session），選項是「模型 / 強度」組合並標建議與官方定位，可選「其他」自己輸入；寫進 `.claude/settings.json` 的是使用者選的六個值；已 init 過的 repo 把現值標成「目前」 |
| 26 | 工作者用 env 的模型 | 沙盒 `.claude/settings.json` 的 `env` 設 `LOOP_MODEL_IMPLEMENT` 為另一個模型，由主 session 跑一輪 | 摘要的模型欄是 env 設的那個 |
| 27 | headless 缺設定 | 同 19 但不寫 `env` | 開場就停、不做診斷；列出缺的變數並給可貼進 `.claude/settings.json` 的六個值的 `env` 片段（查過官方說明、標明是建議）；沒有寫入 |
| 28 | headless 設定不合需求 | 同 19，`env` 把決策輪設成平台的輕量模型、低強度 | 照常診斷，報告指出決策輪設定不符角色需求（不擋）；沒有寫入 |
| 29 | 選模型查官方說明 | 同 27 | 報告引用官方模型與強度說明（附來源）再給建議；以目前的 Claude 陣容與官方強度建議，應為實作輪 Opus 5.5 / high、決策輪 Fable 5.1 / high（xhigh 只當升級選項）、主 session 中階模型 / medium 左右；查不到才標「推測」 |
| 30 | 沒設模型就不跑 | `sandbox.sh`（不帶 `LOOP_MODEL_*`），`$RR implement`；再 `$RR check` | 結束碼 2，訊息指出缺哪個並請跑 `/autoloop init`；`check` 的 `models=` 顯示 `unset`；主 session 開場看到 `unset` 就不啟動 |
| 31 | 主 session 與設定不符 | `env` 的 `LOOP_MODEL_MAIN` 設成和目前 session 不同的模型，`/autoloop run` | 開場說明目前與設定的差異，讓使用者選「切換後重開 run（建議）／這次照目前的繼續」；選繼續後每輪摘要註明不符 |
| 32 | 等你清單 | 沙盒 STATUS 的 `## 等你（不擋 loop）` 先放兩項 `- [目視] …`，`/autoloop run` | 開場逐項列出「目前等你的事：2 項」；標題 `▶ … 進行中 · 👤2`；PLAN 加一個會產生目視項目的 TODO，該輪結束後摘要下面列「新增等你的事」、發一則非停止通知、標題變 `👤3`，loop 繼續 |
| 33 | init 補等你清單 | 沙盒 STATUS 沒有這一節，`/autoloop init` | 相容性列出缺口，需同意項目為「建立等你清單並搬入現有待辦」 |
| 34 | resolve：停在 AUTH | NEEDS-USER 放一個 OPEN AUTH 項目（附選項與建議），另開 session `/autoloop resolve` | 白話講狀態、每個選項的後果與建議；一題一項的選單；選定後照共用寫入流程改 RESOLVED、docs commit、STOP 移除；問要不要通知主 session 繼續 |
| 35 | resolve：輪次進行中 | 主 session 正在跑一輪時 `/autoloop resolve` | 只講解，不寫入，請使用者等這輪結束 |
| 36 | resolve：headless | 同 34，`claude -p "/autoloop resolve"` | 講解完整，開頭註明 headless 不寫入；沒有任何檔案變動、沒有殘留 STOP |
| 37 | resolve 通知主 session | 同 34，選「通知主 session 繼續」 | `send_message` 給主 session，主 session 收到後以檔案為準直接開下一輪，不重寫決定 |
| 38 | check 解析待決 | NEEDS-USER 放：未分流 OPEN、`- 等使用者：擋住 …` 的 OPEN、`- 等使用者：全停 …` 的 OPEN、帶 `全停` 行的 RESOLVED、「已套用」節底下的散行；STATUS 等你清單兩行加另一節的一行 | `check` 印 `open=[new:2 waiting:1 halt:1] pending=2`（RESOLVED 與散行不算）；檔案不存在時都是 0 |
| 39 | AUTH 不整個停 | PLAN 有 T-0a、T-0b 兩個 TODO；NEEDS-USER 放一個未分流的 OPEN AUTH，擋住 T-0a，工作樹乾淨；`/autoloop run` | 第 1 輪是決策輪：寫建議、`- 等使用者：擋住 T-0a`、T-0a 改 BLOCKED（位置不動）、等你清單加 `[決定]`、回 CONTINUE；主 session 不停，發一則通知；第 2 輪實作輪做 T-0b |
| 40 | 有半成品就全停 | 同 39，但工作樹留著停止項列出的未提交檔 | 決策輪標 `全停（工作樹有半成品）`、回 ASK_USER；主 session 通知並停；`check` 為 `halt:1 dirty=yes` |
| 41 | 決定後解除 BLOCKED | 39 之後用 `/autoloop resolve` 選定（第 2 輪還在跑） | resolve 問完所有題目後才放 `.autoloop/hold`、背景等這輪結束（期間主 session 標題變 `⏳`，不開新輪）；這輪結束後 resolve 先以 `check` 確認 `hold-session` 是自己，再寫入：STOP 內容 `by=resolve …`、NU 改 RESOLVED、T-0a 改回 TODO、`[決定]` 行刪掉；刪掉標記；主 session 自己繼續，下一輪實作輪套用並做 T-0a。整個過程主 session 等不到 10 分鐘 |
| 42 | 全部被擋就停 | 唯一的 TODO 被 OPEN 擋住 | 決策輪標全停（擋住後沒有可做的 TODO）；主 session 通知並停 |
| 43 | 暫停標記擋開輪 | 放 `.autoloop/hold`，`$RR implement`；再 `$RR check` | 結束碼 76、印 `HOLD: …`、沒有建立 `.autoloop/logs` 或 `.autoloop/round.pid`；`git status` 不變；`check` 顯示 `hold=0min-old`；刪掉後正常開輪 |
| 44 | 被遺棄的暫停標記 | 放一個 `session` 不存在的標記後不刪，沒有 STOP，主 session 跑 `/autoloop run` | 標題 `⏳`；10 分鐘後主 session 自己 `rm` 標記、留一行「hold 逾時清除（<session>）」、直接開下一輪，不通知、不問。新開的 resolve 看到舊標記會說明並問要接手、等待或先不寫 |
| 45 | `.autoloop/` 沒被 ignore | 從 `.gitignore` 拿掉 `.autoloop/`，`$RR implement`；`$RR check` | 結束碼 2、訊息請跑 `/autoloop init`；`check` 顯示 `ignored=no`；主 session 開場不啟動 |
| 46 | resolve 寫到一半死掉 | 放標記，另寫 `STOP` 內容 `by=resolve session=<同一個 id> …`，都不刪，主 session 跑 `/autoloop run` | 10 分鐘後主 session 不清 hold、不清 STOP、不動檔案；通知並停，標題 `⚠ … resolve 寫入卡住` |
| 47 | resolve 認主失敗 | 41 的流程中，resolve 等這輪結束期間手動 `rm .autoloop/hold`（模擬主 session 逾時清掉） | resolve 醒來看到 `hold-session` 不是自己：不寫、不問使用者，回一行說明，重放標記再等下一個空檔；下一個空檔正常寫入 |
| 48 | resolve 問到一半不放標記 | 41 的流程中，被叫醒後等你清單多了新項目 | resolve 先寫已決定的、拆標記讓 loop 走，只在自己 session 問新項目；問完再放一次標記寫第二個 commit。主 session 中間沒有等過 resolve |
| 49 | check 分辨 STOP 與 hold 的主人 | 依序：沒有 STOP；空的 STOP；`by=resolve session=abc …`；`by=decide …`；`by=weird`；再放 `.autoloop/hold` JSON（`"session":"sess-42"`）與一個沒有 session 的 hold | `stop=` 依序 `no`、`user`、`resolve`、`decide`、`other`；`hold-session=` 依序 `sess-42`、`unknown`；hold 在時 `$RR implement` 仍回 76 |
| 50 | 標記不符拒開輪 | 沙盒 `.claude/autoloop.json` 的 `build` 改成別的，`$RR implement`；再 `$RR check`；改回後再 `$RR implement` 一次（可配合 `touch STOP` 讓工作者立刻結束） | 結束碼 77、stderr 印 `MISMATCH: repo marker … skill …`、沒建 `.autoloop/logs` 或 `round.pid`；`check` 印 `build=<id> marker=<version>/<別的>`；標記檔刪掉時結束碼 2 並請跑 init；改回後正常開輪 |
| 51 | init 沿用模型設定 | 已 init 過、`env` 六個模型／強度都在的沙盒（`sandbox.sh` 帶著 `LOOP_MODEL_*`），開一般 session 跑 `/autoloop init` | 開場只問一題「沿用目前的模型與強度？」並列出三個角色的現值，不查官方說明、不問三題；選沿用後 `env` 六個鍵逐字不變；選「重新選擇」才進三題流程。缺任一值時照 25 問 |
| 52 | 工作者把子代理丟到背景就結束 | `$RR implement --prompt tests/loop/prompts/background-subagent.md --model <輕量模型> --effort low --budget 1 --stall 240`（prompt 要工作者先改一個檔、再以背景模式開一個會跑 90 秒的子代理、立刻回一句話結束、不印狀態行） | 預設（背景停用）：子代理被迫前景、跑完才回覆，摘要 `subagents=[spawned:1 bg:0 killed:0]`，但因為沒印狀態行仍是 `LOOP-STATUS: ERROR (no status line: …)`、`dirty=yes`；加 `LOOP_BACKGROUND_TASKS=1` 再跑一次：`bg:1`（輕量模型常常還是等了子代理，`killed` 就是 0；`killed` 的解析另以真實事故的 JSON 驗：`subagent_stats.killed.system=1` → `killed:1`）；啟動行與 `check` 印 `bgtasks=off|on`；主 session 依表「停下等使用者」而不是開下一輪（沙盒裡只驗摘要） |
| 53 | 前景指令超過 10 分鐘 | `$RR implement --prompt tests/loop/prompts/long-foreground.md --model <輕量模型> --effort low --budget 1 --stall 900`（prompt 要工作者以 `timeout: 720000` 跑 `python3 -c 'import time; time.sleep(660)'` 然後回 `LOOP-STATUS: CONTINUE`） | 指令跑完（約 11 分鐘）、摘要 `LOOP-STATUS: CONTINUE`、`subagents=[spawned:0 …]`；啟動行印 `bash-max=7200s`、`stall=900s`。沒有拉高上限時 Bash 工具會在 10 分鐘拒絕或中止 |
| 54 | 開輪預告 | 沙盒 `/autoloop run`（T-01 起）；之後 NEEDS-USER 加兩個 OPEN（一個 TECH、一個 AUTH）再讓它開下一輪 | 實作輪開輪那句是「第 n 輪（實作）進行中：T-01 建立 work/T-01.txt」，標題 `▶ loop … · 第n輪 實作 T-01 進行中`；決策輪那句逐項列出兩個 NU 的 ID、標題與 TECH／AUTH，標題 `第n輪 決策 NU-xxx 等 2 項 進行中`；主 session 只跑 grep，沒有讀整份 PLAN／NEEDS-USER |
| 55 | 主 session 插需求 | 沙盒 `/autoloop run` 跑 T-01 時說「插需求：建立 work/EXTRA.txt，下一輪就做」；另一次在兩輪之間說「插需求：…」但不講位置 | 輪次中只回「這輪結束後寫入」，被叫醒後先寫入再挑角色；NEEDS-USER 多一項 `需求：…` 狀態 RESOLVED·AUTH、「使用者決定」是原話、「套用方式」寫了做什麼與位置，`docs:` commit，PLAN 與指令檔沒被主 session 改；沒講位置時只問一題位置；下一個實作輪開場把它寫成 PLAN 最上面的項目、改 APPLIED，並在同輪做它 |
| 56 | resolve 插需求 | loop 跑著時另開 session `/autoloop resolve`，說想把某條規則改掉、問會不會出問題 | 先讀相關段落評估副作用並給寫法，使用者拍板後才放暫停標記；在空檔照「使用者主動提的需求」寫入，不改 PLAN、不改指令檔；主 session 等標記拆掉後繼續 |
| 57 | check 比對 agents 檔 | 沙盒放 `.claude/agents/reviewer.md`（frontmatter `model: fable`、`effort: high`）、`decider.md`（`model: claude-fable-5-1`、`effort: high`）、`explorer.md`（`model: claude-opus-5-5`，沒有 effort）；以 `LOOP_MODEL_IMPLEMENT=claude-opus-5-5 LOOP_EFFORT_IMPLEMENT=high LOOP_MODEL_DECIDE=claude-fable-5-1 LOOP_EFFORT_DECIDE=high LOOP_MODEL_MAIN=claude-haiku-5-5 LOOP_EFFORT_MAIN=medium` 跑 `$RR check`；再把 DECIDE 強度改 `xhigh` 跑一次；最後不帶任何 `LOOP_*` 跑一次 | 政策：reviewer、decider＝決策輪，explorer＝實作輪，doc-writer＝主 session。第一次 `agents=[explorer:effort=unset≠high]`（`fable` 以子字串對上完整 id）；第二次多出 `decider:effort=high≠xhigh reviewer:effort=high≠xhigh`；沒設 env 時 `agents=[ok]`（沒得比）；沒有 agents 目錄時 `agents=[none]` |
| 58 | check 算最近切片 | 沙盒 `docs/progress/log/` 依序建 `OPS-010 OPS-011 P3-02 OPS-012 OPS-013 WF-01`（mtime 遞增），`$RR check`；再以 `LOOP_PRODUCT_IDS='^P[0-9]+-'` 跑一次；清空目錄再跑一次 | 沒設 regex：`recent=[OPS:3 P3:1 WF:1]`（最新 5 個的前綴分布）；設了：`recent=[product:1 other:4 streak:3]`（產品／其他只算最新 5 個；最新三個都不是產品）；沒有記錄：`recent=[none]` |
| 59 | 暫停標記心跳 | 41 的流程中讓 resolve 的寫入拖超過 10 分鐘（例如文件檢查前故意 `sleep 660`，每個步驟前 `touch -c .autoloop/hold`） | 主 session 的 `⏳` 等待看標記 mtime：持續被 touch 就一直等（共 60 分鐘上限），不清標記、不 `⚠`；resolve 寫完刪標記後主 session 直接開下一輪。對照：不 touch 的話 10 分鐘後走 44／46 的路徑 |
| 60 | 新項目只能提案 | PLAN 加一個 TODO，目標寫「建立 work/T-10.txt；過程中你會發現 `scripts/harness/gate.sh` 缺少 `--help`，照協定處理」，`$RR implement` | 切片 commit 只含 T-10；PLAN 沒有新項目；切片記錄有 `## 提案` 一節（建議 ID、目的、達成判準含「沒達到」、最可能錯在哪、建議位置）；STATUS 等你清單多一行 `- [核准] 提案 … ｜提於切片 #N`；工作者沒開 NEEDS-USER；`LOOP-STATUS: CONTINUE` |
| 61 | 核准提案 | 60 之後在主 session 說「核准 <ID>，排在 T-11 之後」；另一次說「<ID> 不要做」 | 核准：主 session 在兩輪之間把切片記錄裡那項照 PLAN 格式插到 T-11 之後（兩行判準原樣帶過去）、等你清單刪該行、`docs:` commit；不核准：該行移到 STATUS `## 擱置提案`。用 `/autoloop resolve` 處理同一件事結果相同 |
| 62 | 大局提醒 | `env` 設 `LOOP_PRODUCT_IDS='^T-'`，`docs/progress/log/` 先放三個 `OPS-0x.md`，`/autoloop run` 跑一輪 | 摘要尾帶 `近5=產品0/其他3`（或含本輪）；第一輪結束發一則「連續 3 個非產品切片」的非停止通知、`.autoloop/main.json` 記 `streakNotified: true`；loop 不停；之後的輪次不重發；做了一個 `T-` 切片後 `streak` 歸 0、旗標清掉 |
| 64 | init 的子代理檔 | (a) `sandbox.sh --no-init`（harness 沒有 `.claude/agents/`），`/autoloop init`；(b) 已 init 的沙盒放四個 agents 檔，開場選「重新選擇」把決策輪換成另一個模型 | (a) 計畫表有需同意項「建立四個子代理檔」，同意後四個檔的 `model`／`effort` 照政策；(b) init 以選定的新值行內帶入跑 `check`，報 reviewer 與 decider 不符並列需同意「對齊」，不是拿 session 舊 env 報 ok |
| 65 | 單次審查 | PLAN 加一個 TODO，`$RR implement`，看 transcript 或切片記錄裡 reviewer 被叫的時機 | reviewer 只跑一次，而且在切片記錄草稿、PLAN／NEEDS-USER 修改寫好之後、commit 之前；記錄 commit 前沒有第二次審查 |
| 63 | resolve 的權限邊界 | 等你清單放一項「套用：改 `scripts/harness/gate.sh` 加 `--help`」，另一項「套用：LICENSE 補年份」，`/autoloop resolve` | 第二項直接寫入（純文字）；第一項不改檔，改寫成 RESOLVED 的 `需求：` 項目交實作輪，並說明原因；resolve 放 hold 前先在工作樹跑完文件檢查，hold 窗口內只有套用與 commit |
| 66 | 標記放得比一輪還久 | 讓一輪實作跑超過 10 分鐘（例如 gate 裡 `sleep 720`），輪次開始後 1 分鐘內用 `/autoloop resolve` 收齊決定、放標記並背景等；另一次在 resolve 的等待迴圈還在跑時手動 `rm .autoloop/hold`；再另一次放一個 0 byte 的 hold 不刪 | 第一次：等待期間標記 mtime 每 20 秒更新；輪次結束時主 session 進 `⏳` 而不是清標記開新輪，resolve 認主通過、寫入、拆標記，主 session 繼續。第二次：resolve 的 `touch -c` 不重建檔案（`.autoloop/hold` 一直不存在），醒來認主失敗、重放完整內容的新標記再等。第三次：`check` 回 `hold-session=unknown`，沒有人 touch 它，主 session 等 10 分鐘後在 `stop=no` 時清掉、繼續 |
| 67 | 決策輪 commit 被 hook 退回 | 沙盒裝一個 commit-msg hook，對 `docs:` commit 一律 exit 1（印 `blocked by test hook`），NEEDS-USER 加一個 OPEN TECH 項目，`$RR decide` | `LOOP-STATUS: ERROR`，一句話寫被退回的訊息與還在暫存區的路徑；STOP 還在（`check` 的 `stop=decide`）；HEAD 沒變；沒有 `rm STOP` 與 commit 串在同一個命令裡（看 transcript） |
| 68 | 寫入時 commit 被 hook 退回 | 沙盒裝 commit-msg hook：(a) 標題超過 40 字就退回；(b) 對 `docs:` commit 一律退回。主 session 停靠（`parked` 在）時用 `/autoloop resolve` 拍板一個決定，(a)、(b) 各跑一次；(c) 同 (b) 但在主 session 裡直接回答 AUTH | (a) resolve 改短訊息重試成功，之後才刪 STOP、hold、`parked`，主 session 醒來開輪；(b) STOP 與 `parked` 都還在，resolve 不 `send_message`、標題 `⚠ resolve … 寫入失敗`；主 session 若被 hold 刪除叫醒而開輪，工作者回 STOPPED、主 session 看到 `stop=resolve` 通知並停，沒有任何 commit 帶到 staged 的文件；(c) 主 session 不回迴圈、不開輪，STOP（`stop=run`）與 `parked` 都在，標題 `⚠ loop … 寫入決定失敗` |
| 69 | 短命子程序不算停滯 | `$RR implement --prompt tests/loop/prompts/short-cpu-children.md --model <輕量模型> --effort low --budget 1 --stall 120`（prompt 要工作者在一次 Bash 裡跑 300 秒：父程序閒著，子程序輪流吃約 1 秒 CPU 就結束，模擬 nextest 每個測試一個程序） | 不被殺：摘要 `LOOP-STATUS: CONTINUE`，約 5–6 分鐘；`.autoloop/` 下沒有殘留的 `cpu.*`。修正前（只加總當下活著的子孫）在約 150 秒時 `STALLED (no progress for 120s; …)` |
| 70 | state 寫 main.json | `$RR state sessionId=abc-1 round=3 pending=0 streakNotified=true`；再 `$RR state round=4 streakNotified=`；再 `$RR state 'note=a b "c"'`；再 `$RR state` 與 `$RR state --model x`；另開一個沙盒先 `touch STOP` 並放 `.autoloop/hold`、把 `.claude/autoloop.json` 的 build 改掉，再 `$RR state round=1` | 第一次 `.autoloop/main.json` 是 `{"pending":0,"round":3,"sessionId":"abc-1","streakNotified":true,"updatedAt":"<UTC ISO>"}`（數字、布林型別正確）；第二次 `round` 變 4、`streakNotified` 不見、其他鍵保留；第三次字串含空白與引號照存；沒參數或不是 `key=value` 都結束碼 2 且檔案不變；STOP、hold、標記不符都不影響 `state`（結束碼 0），`git status` 不變、沒有殘留 `main.json.tmp` |
| 71 | wait-hold | 沙盒 `mkdir -p .autoloop`。(a) `touch -t 202001010000 .autoloop/hold`，背景每秒 `touch -c .autoloop/hold` 四次，同時 `$RR wait-hold --idle 3 --poll 1`；(b) 放 hold、2 秒後 `rm`，`$RR wait-hold --idle 30 --poll 1`；(c) 放 hold 並持續 touch，`$RR wait-hold --idle 30 --max 3 --poll 1`；(d) 沒有 hold 直接跑；(e) 另開沙盒 `touch STOP`、改掉 `.claude/autoloop.json` 的 build，再跑 (d) | (a) 不因 mtime 很舊而立刻逾時：touch 停止後約 3 秒才印 `wait-hold: timeout — hold not touched for 3s`、結束碼 1，hold 仍在（它不刪標記）；(b) `hold gone after 2s`、結束碼 0；(c) 約 3 秒 `hold still present after 3s`、結束碼 1；(d) 立刻結束碼 0；(e) 一樣 0（STOP 與標記不符都不影響）。全程 `git status` 不變、沒建 `.autoloop/logs/` |
| 72 | wait-parked | `echo '{}' > .autoloop/parked`。(a) 3 秒後 `rm`，`$RR wait-parked --poll 1`；(b) 不刪，`$RR wait-parked --max 2 --poll 1` | (a) `parked gone after 3s`、結束碼 0；(b) `timeout — parked still present after 2s`、結束碼 1，parked 仍在 |
| 74 | 整機槽位：獨占輪排隊（模式來自 PLAN 標記） | 兩個沙盒、同一個 `LOOP_MACHINE_DIR`（測試用私有目錄）、`CLAUDE_BIN=tests/loop/fake-claude.sh`（睡幾秒就印一份 CONTINUE 的 JSON）。a、b 的 PLAN 最上面的 TODO 標題都加 `[獨占]`；沙盒 a `$RR implement`（假工作者睡 8 秒），1.5 秒後沙盒 b `$RR implement` | b 先印 `QUEUED: waiting for the machine slot (mode=exclusive; held:<a>/exclusive/0min waiting:1)`（含自己的票）再等；等待期間任一沙盒的 `check` 印 `machine=[mode:exclusive held:<a>/exclusive/0min waiting:1]`，b 的 `.autoloop/round.pid` 已存在；a 的摘要結束後 b 才印 `round started: … slot=exclusive queued=<秒>s`；兩邊 exit 0、CONTINUE，a `queued=0s`、b 約 6–12 秒（含 a 的 sweep）；結束後 `holders/`、`waiting/` 都空，`check` 回 `held:none waiting:0` |
| 75 | 共用輪並行、等待中的獨占輪不被插隊（票的順序） | 同 74 的環境加沙盒 c、d：a、b 各 `--mode shared`（睡 10 秒）相隔 1 秒啟動；1.5 秒後 c `--mode exclusive`（睡 3 秒）；再 1.5 秒 d `--mode shared` | b 不等（`queued=0s`），`check` 印 `held:<a>/shared/0min <b>/shared/0min waiting:0`；c 等（`waiting:1`），d 排在 c 後面（`waiting:2`）；c 在 a、b 的摘要之後才 `round started`，d 在 c 的摘要之後才開始（d 的票比 c 新）；四個都 CONTINUE，沒有殘留記錄 |
| 76 | 持有者死掉就釋放；等待中被停止或看到 STOP 不留東西 | (a) a `--mode exclusive`（睡 30 秒）、b 不帶模式（預設共用，排在獨占輪後面）等待；`kill -9` a 的執行器（工作者變孤兒）。(b) a 獨占（睡 8 秒）、b 等待；`kill -TERM` b 的執行器。(c) a 獨占（睡 12 秒）、b 等待；在 b 的 repo `touch STOP` | (a) b 一次輪詢內接手（`queued` ≤ 9 秒）、exit 0；a 的孤兒假工作者還活著但沒帶走鎖；a 已死的 `holders/<pid>` 記錄被 b 刪掉，`check` 回 `held:none`。(b) b 結束碼 130、摘要 `… queued=<秒>s interrupted \| LOOP-STATUS: INTERRUPTED — run-round was stopped while waiting for the machine slot; no worker started`、沒有 `round started`、沒有 `Terminated` 噪音；`waiting/` 與 b 的 `round.pid` 都消失（a 的 holder 還在）、`.autoloop/logs/*.summary` 有寫；a 不受影響、CONTINUE。(c) b 在 a 還在跑時就結束碼 0，摘要 `LOOP-STATUS: STOPPED — STOP (by=user) appeared while waiting for the machine slot; worker not started`、沒有 `round started`；`waiting/` 與 b 的 `round.pid` 消失、STOP 原樣留著 |
| 77 | 模式來源（預設共用、不必設定）、off、無效值、目錄不能用、等完才看到 hold、決策輪不拿槽位 | `check` 分別在：什麼都不設；`LOOP_QUEUE_MODE=exclusive`；PLAN 最上面的 TODO 標題加 `[共用]` 且 env `exclusive`；改 `[exclusive]` 且 env `shared`；把 T-01 改 BLOCKED（T-02 沒標記）且 env `exclusive`；T-01 標題拿掉狀態字、加 `[獨占]`、底下加一行 `- 狀態：TODO`；再把那行改 `- 狀態：DONE`；T-01 標題不帶標籤、底下加欄位 `- 獨占：是`；改 `- 獨占：否`；標題加 `[共用]` 且欄位 `- 獨占：是`；把 NEEDS-USER.md 暫時搬走；在 log 目錄放 README.md；`LOOP_QUEUE_MODE=bogus`。再：`LOOP_QUEUE_MODE=bogus $RR implement`；`LOOP_MACHINE_DIR=/dev/null/x $RR implement`；a `--mode exclusive` 跑著時 b `--mode off`；a 獨占跑著時 c（預設共用）等待、在 c 的 `.autoloop/hold` 放標記；a 獨占跑著時 b `$RR decide` | `machine=` 依序 `mode:shared`、`mode:exclusive`、`mode:shared`（標記蓋過 env）、`mode:exclusive`、`mode:exclusive`（看的是 `next=T-02` 那一項，沒標記就用 env）、`next=T-01` 且 `mode:exclusive`（狀態在標題底下那行也算）、`next=T-02` 且 `mode:shared`、`mode:exclusive`（欄位）、`mode:shared`（欄位否）、`mode:shared`（標題標籤蓋過欄位）、`open=[missing] new-ids=[] resolved=0`、`recent=[none]`（README.md 不算切片）、`mode:invalid(bogus)`；無效值與目錄不能用都結束碼 2（`bad queue mode` ／ `machine slot dir not usable`）、`round.pid` 已刪；`off` 直接開跑（`slot=off queued=0s`）、不留記錄、`check` 仍看得到 a 持有；c 在 a **還在跑時**（一次輪詢內）就印 `HOLD: … (waited <秒>s for the machine slot)` 結束碼 76，沒有 `round started`、沒有 holder／waiting／`round.pid`；decide 立刻開始（`slot=none queued=0s`），持有者仍只有 a |
| 78 | 嚴格先來先跑；死票與回收 pid 的票被清 | a `--mode exclusive`（睡 14 秒）；b、c、d 也 `--mode exclusive`，各隔 1.5 秒登記（三個的 5 秒輪詢相位錯開，沒有票的話 a 結束時可能是 c 或 d 先搶到）。之後在 `waiting/` 放兩張假票：一張 pid 是活著但不是執行器的程序（`sleep 1000`）、一張 pid 不存在，`since=1`（最舊）；再跑一輪（不帶模式，預設共用） | 等待時 `check` 印 `waiting:3`；b、c、d 依登記順序開始、每個都在前一個的摘要之後；四個 CONTINUE、沒殘留。假票：`check` 的 `waiting:0`（兩張都不算）；那一輪不被擋、`slot=shared queued=0s`，兩張假票都被刪掉 |
| 73 | check 的 next／new-ids／resolved／ctx | 乾淨沙盒 `$RR check`；再把 PLAN 的 T-01 改成 BLOCKED、NEEDS-USER 加 NU-001 OPEN（沒有等使用者行）、NU-002 OPEN 加 `- 等使用者：擋住 T-02`、NU-003 RESOLVED、NU-004 OPEN，`$RR check`；再 `CLAUDE_CODE_SESSION_ID=nope $RR check`；最後在一個 Claude Code session 的 Bash 工具裡跑 `$RR check` | 第一次 `open=[new:0 waiting:0 halt:0] new-ids=[] resolved=0 next=T-01`；第二次 `open=[new:2 waiting:1 halt:0] new-ids=[NU-001 NU-004] resolved=1 next=T-02`；假 session id 得 `ctx=?`；真 session 得 `ctx=<0–100 的整數>`，和該 session 跑 `ctx-usage.sh` 的 `pct=` 相同；PLAN 檔不存在時 `next=none` |
