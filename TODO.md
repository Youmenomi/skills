# 待辦與設計記錄

1.0.0 之前的待辦，以及已討論過的結論。做完的項目刪掉，結論併進 README 或 SKILL.md。

## 通用版：多 agent、多作業系統（計畫 2026-12-06）

目標：第一次發布前，架構能嫁接其他 agent（先做 Codex）與原生 Windows（Git Bash，不用 WSL）。**第一階段只做架構與 Claude（macOS）正確**；其他實作照下面的接法之後補，第一階段不寫。

### 原則

- 協定與平台無關，一字不動：PLAN、STATUS、NEEDS-USER、摘要行、`next` 的輸出、結束碼、鎖、整機槽位。平台差異只放在兩種轉接檔、一份工作者 prompt 附註、一份主 session 能力表。
- 兩條獨立的軸：
  - **agent**：誰當工作者、誰當主 session。工作者每個角色各選：`LOOP_AGENT_IMPLEMENT`、`LOOP_AGENT_DECIDE`（accept 跟 decide），預設 `claude`。主 session 是哪個 agent，由使用者在哪個 app 開 run 決定。
  - **OS**：程序怎麼啟動、怎麼殺、怎麼算 CPU。
- 核心不得出現平台字眼：`check.sh` 加規則，`run-round.sh`、`next.pl`、prompt 主檔出現 `claude`、`.claude/projects`、`setpgrp`、`lsof`、`/proc` 之類就 FAIL。白名單只有轉接檔與附註。

### 檔案

```
assets/
  run-round.sh          核心：角色、鎖、排隊、gates、items、摘要、check、next；只呼叫轉接函式
  agents/claude.sh      agent 轉接（被 source）
  agents/claude.md      工作者 prompt 附註：子代理怎麼等它回來、agent 定義檔在哪、上下文怎麼量
  os/posix.sh           OS 轉接：macOS、Linux
  hosts/claude-code.md  主 session 的能力表（init、run、resolve、audit 開場查）
之後：agents/codex.sh、agents/codex.md、os/windows.sh、os/winjob.ps1、hosts/codex.md
```

### agent 轉接（`agents/<名>.sh` 定義這些函式）

| 函式 | 做什麼 | claude（第一階段） | codex（之後） |
|---|---|---|---|
| `agent_bin` | 找 CLI；`check` 印 `agent=` | `CLAUDE_BIN`，否則 `~/.local/bin/claude` | `CODEX_BIN`，否則 PATH 上的 `codex` |
| `agent_launch` | 組參數與環境變數，交給 `os_spawn_group` 啟動，輸出到 `$OUT`、`$ERR` | `claude -p … --session-id --permission-mode auto --permission-prompts none --model --effort --max-budget-usd --output-format json`；關背景任務、拉高 Bash 上限 | `codex exec --json -o <檔> -m <模型> -c model_reasoning_effort=<強度> -s workspace-write -c approval_policy="never"`，網路用 `-c sandbox_workspace_write.network_access=true` 另開；prompt 從 stdin 給 |
| `agent_session` | 這輪的 session id | 啟動前產生 uuid | 啟動後讀 `--json` 第一個 `thread.started` 的 `thread_id` |
| `agent_transcripts` | 停滯偵測要看的檔（含子代理） | `~/.claude/projects/*/<sid>.jsonl` 與子代理目錄 | `~/.codex/sessions/YYYY/MM/DD/rollout-*-<id>.jsonl` |
| `agent_tool_tail` | 停滯時列最後幾個工具呼叫 | transcript 的 `tool_use`／`tool_result` | rollout 的 item |
| `agent_result` | 結果正規化成摘要欄位：is_error、denials、cost（拿不到寫 `?`）、tokens、turns、subagents、最後回覆裡的 LOOP-STATUS | `--output-format json` | `-o` 的最後回覆加 `turn.completed` 的 usage |
| `agent_budget` | 花費上限誰來擋 | 原生 `--max-budget-usd` | 沒有金額上限：執行器取樣時加總 token，超過 `LOOP_TOKENS_<角色>` 就照停滯流程收掉 |
| `agent_ctx` | `ctx-usage.sh` 用：session id → ctx（token 數）、compacted、model、effort；門檻是 token 數，不需要視窗大小 | 現有 `ctx-usage.sh` 的邏輯 | rollout 的 `token_count`（`last_token_usage.total_tokens`） |
| `agent_self_session` | 工具環境裡自己的 session id | `CLAUDE_CODE_SESSION_ID` | `CODEX_THREAD_ID` |
| `agent_keep` | sweep 不能殺的程序樣式 | `Claude.app`、`Claude Helper`、`claude-code/` | `codex` |
| `agent_files` | init 要寫的 agent 專屬檔 | `.claude/settings.json` 的允許規則、`.claude/agents/*.md` | `.codex/agents/*.toml`、主 session 用的 `.codex/rules/*.rules` |

`claude --bg`（見下方實驗記錄）之後也可以做成一個 agent 轉接 `claude-bg`，不必改核心。

### OS 轉接（`os/<名>.sh`）

| 函式 | posix（第一階段，現有程式碼搬過去） | windows（之後） |
|---|---|---|
| `os_spawn_group` | perl `setpgrp` 後 exec | `winjob.ps1`：工作者放進 Job Object、設 `KILL_ON_JOB_CLOSE`；每 2 秒看執行器的 winpid，執行器不在就關 Job（TaskStop 在 Git Bash 下可能留孤兒，這樣不管執行器怎麼死都收得掉） |
| `os_kill_group` | `kill -TERM`／`-KILL -- -PID` | 關 Job |
| `os_group_cpu` | `ps` 加總子孫 CPU | Job 的帳務資訊 |
| `os_cwds`（sweep） | `/proc` 或 `lsof` | 不需要：工作者生的程序由 Job 收掉，sweep 只清 lock |
| `os_live_runner` | `kill -0` 加 `ps -o command=` | `/proc/<pid>/winpid` 加 `tasklist` |
| `os_mtime`、`os_loadavg`、`os_uuid`、`os_disk_free` | 現有 | Git Bash 版 |
| `os_notify` | `LOOP_NOTIFY_CMD` | 同左，預設 Windows toast |

選哪個：`uname -s` 是 Darwin、Linux → posix；MINGW*、MSYS* → windows。

### 設定與標記

- 現況：`LOOP_*` 寫在 `.claude/settings.json` 的 `env`，靠 Claude Code 帶進環境；換別的 agent 當主 session，執行器就拿不到設定。標記檔 `.claude/autoloop.json` 有 commit，但內容（`build`、`assets` 路徑）是「這台機器裝了哪一版」：每次重裝每個 repo 都要 commit 一次（web-games、cloudtick、threejs-character 都有一串「重裝後更新版本標記」），換台電腦或別人 clone 下來 build 不同，run 就不啟動。
- 改成依性質分三類：
  - **專案規則**（追蹤）：模型、強度、`LOOP_PROFILE`、停滯時間、預算、產品 ID、sweep 名單等「這個 repo 怎麼跑」的決定。放專案裡的中立檔（不在任何 agent 的資料夾），執行器自己讀（環境變數有值時優先），再 export 給工作者與 repo 的 harness 腳本。個人覆寫放不追蹤的本機檔（取代 `settings.local.json` 的角色）。
  - **安裝狀態**（不追蹤，每台機器各自）：`version`、`build`、`assets` 路徑。放 `.autoloop/`（已被 ignore）。重裝後重跑 init 不再產生 commit。「已 init 過」改看追蹤的專案規則檔在不在；新機器沒有安裝狀態，run 會請你先 init。
  - **agent 專屬**（留在該 agent 的資料夾）：允許規則、子代理定義檔。
- 第一階段要盤點所有直接讀 `$LOOP_*` 的地方（工作者 prompt、run／resolve 文件、repo 的 harness 腳本），確認改由執行器 export 或從 `settings`／`check` 的輸出讀之後一樣拿得到。
- 已 init 的 repo（web-games、mono-cd、cloudtick、threejs-character、slots-daggers）：依「不寫相容程式碼」，init 不處理舊的 `.claude/autoloop.json` 與 `env`；第一階段完成後逐 repo 手動搬一次。
- **已定（2026-12-07）**：專案規則放 repo 根目錄的 `.autoloop.json`（追蹤）；個人覆寫 `.autoloop/local.json`、安裝狀態 `.autoloop/install.json`（都在已 ignore 的 `.autoloop/`，不追蹤）。不放 `.autoloop/config.json`：要在 ignore 裡開例外。

### prompt 與互動 session

- 工作者 prompt（implement、decide、accept、reviewer、visual-qa）主檔用中立的說法（「子代理」「等它回來再繼續」「量上下文」）。具體做法寫在 `agents/<名>.md`，執行器啟動時接在 prompt 後面，和現在的 `BASH-SHELL:` 行一樣。
- init、run、resolve、audit 是互動 session：開場判斷 host（Claude Code 查得到 `ToolSearch`；Codex 有 `CODEX_THREAD_ID`），照 `hosts/<名>.md` 的能力表做：

| 能力 | claude-code（第一階段） | codex（之後） |
|---|---|---|
| 等一輪結束 | 背景執行，完成時喚醒 | 背景指令，每 5 分鐘 `write_stdin` 查一次（不會自動喚醒） |
| 停一輪 | TaskStop | 寫 STOP，再殺 `round.pid` |
| 有選項的提問 | AskUserQuestion | 文字列選項、回編號（`request_user_input` 預設只在 Plan 模式） |
| 自己的上下文 % | `get_usage` | `ctx-usage.sh` 讀 rollout |
| 標題、藍點、推播 | 桌面 app 工具 | `notify` 設定接 `LOOP_NOTIFY_CMD` |
| resolve 叫醒主 session | `send_message` | 沒有：請使用者自己切回去說「繼續」 |
| 允許規則 | `.claude/settings.json` 的指令前綴 | `.codex/rules/*.rules` 的 `prefix_rule`（比對 argv） |

- `RUNNER.md` 改寫成「轉接介面規格」：兩種轉接檔的函式契約、host 能力表、各自的驗收清單。取代「請該平台的 AI 自己寫執行器」。

### 階段

1. **現在：架構 + Claude 正確（macOS）**
   - 拆檔：核心、`agents/claude.sh`、`agents/claude.md`、`os/posix.sh`、`hosts/claude-code.md`。純搬移：摘要行、結束碼、`check`／`next` 的輸出不變（`check` 的 `claude=` 若改名 `agent=`，`next.pl` 與測試一起改）。
   - 設定改由執行器自己讀；依待決項決定要不要搬位置。
   - 工作者 prompt 主檔中立化，Claude 專屬的說法搬到附註；互動 session 的 Claude 專屬步驟改成查能力表。
   - `RUNNER.md` 改寫成介面規格。
   - `check.sh` 加「核心不得出現平台字眼」規則。
   - 測試：`fake-claude.sh` 改走轉接；腳本層、工作者層情境全跑；安裝前照規則用真工作者跑一次沙盒。
   - 完成條件：核心 grep 不到平台字眼；Claude 的全部情境照舊通過；使用者看到的行為沒有變化。
2. **之後：Linux 驗證**。Docker 跑腳本層情境，不寫新程式碼。
3. **之後：Codex 工作者**。`agents/codex.sh`、`agents/codex.md`；init 寫 `.codex/agents/*.toml`；`install.sh` 多裝一份到 `~/.agents/skills`；假 codex 自動測試加真 codex 沙盒。
4. **之後：Codex 當主 session**。`hosts/codex.md`。
5. **之後：原生 Windows（Claude Code）**。`os/windows.sh`、`os/winjob.ps1`；init 設 `CLAUDE_CODE_USE_POWERSHELL_TOOL=0`，檢查 Git for Windows 與 perl。在 Windows 11 VM（UTM 或 Parallels，ARM）跑全部情境。
6. **最後，或不支援：Codex 跑在原生 Windows**。Codex 在 Windows 的 shell 預設是 PowerShell，bash 指令都要另外處理。

### 查到的事實（2026-12-05／06；實作前再核對一次）

- Codex CLI 0.174.0（文件已搬到 learn.chatgpt.com/docs）：
  - `codex exec`：`-m`、`-c model_reasoning_effort=`、`-s workspace-write` 預設不開網路；exec 裡任何核准請求都直接拒絕；`--json` 事件有 `thread.started`、`turn.completed`（usage）、`item.*`；`-o` 寫最後回覆；結束碼只有 0／1。
  - 不能預先指定 session id；沒有金額或回合上限（`features.rollout_budget` 是開發中的 token 上限，預設關）。
  - rollout 邊跑邊寫，`token_count` 事件有 `model_context_window`。單一長指令執行期間檔案不動，要靠 CPU 判斷。
  - 子代理：`.codex/agents/*.toml`，背景跑，用 `wait_agent` 等。skill：`~/.agents/skills`、repo 的 `.agents/skills`，用 `$名字` 叫。讀 AGENTS.md，不讀 CLAUDE.md。
  - 互動模式：背景指令結束不會喚醒，要輪詢；`request_user_input` 只在 Plan 模式；模型預設看不到自己的上下文 %；`notify` 設定可接外部指令。
  - 原生 Windows：有安裝程式；shell 預設 PowerShell（pwsh → powershell → cmd）；沙盒 `windows.sandbox = "mxc" | "elevated" | "unelevated"`。
  - 工具環境變數：`CODEX_THREAD_ID`、`CODEX_SESSION_ID`；`CODEX_HOME` 預設 `~/.codex`。
- Claude Code（文件與 changelog 到 2.1.337）在原生 Windows：
  - Git for Windows 是建議、不是必要；有它才有 Bash 工具，而且 PowerShell 工具預設仍是主要 shell，要設 `CLAUDE_CODE_USE_POWERSHELL_TOOL=0`。
  - `claude.exe` 在 `%USERPROFILE%\.local\bin`；transcript 一樣在 `~/.claude/projects/<路徑非英數換成 ->/`。
  - 背景任務停止時連帶收掉分離的子程序，文件只保證 macOS／Linux；有使用者回報 Windows + Git Bash 的 TaskStop 留下孤兒（非官方）。
  - 允許規則的 `~` 在 Bash 規則裡是否展開，文件沒寫，要實測。

## 發布流程與 CI

已決定（2026-12-15）：
- **第一版只支援 Claude Code 在 macOS 上**；Linux 等 CI 的 Linux 測試全過才宣告支援，Codex 與原生 Windows 之後的版本再做（見上面「通用版」）。
- 版本維持 0.0.0 到第一次發布；保留 VERSION、`changes/`、CHANGELOG、`release.sh`。本機安裝用 `BUILD`（`install.sh` 寫入）區分，重裝就要重跑 init，版號不動。
- **發布在本機做**：發布前的沙盒實跑（真的工作者、要登入、花錢）只能在本機，`tested:` 是它的記錄，所以結算也在本機。`release.sh` 先跑 `tests/loop/run-all.sh`（全部腳本層測試）與 `check.sh`，都過才升版、寫 CHANGELOG、刪 change 檔、commit、打 tag、fast-forward `main`（本機沒有 `main` 就建立）；推送自己做。
- `dev` 只用 **fast-forward** 合進 `main`。
- **CI 只驗證、不發布**：每次 push 與 PR，Linux 跑 `check.sh`（幾秒），macOS 跑 `tests/loop/run-all.sh`（乾淨機器上證明測試不依賴本機狀態）。
- 公開：第一次發布後一次強推 `dev`、`main` 與 tag，換掉遠端舊的 1.0.0／2.0.0 歷史；不先刪 `main`（避免 `npx skills add` 裝到 dev、curl 安裝 404 的空窗）。

還沒決定：
- `main` 的保護規則（只接受 fast-forward、要不要擋直接推送）。
- 要不要建 GitHub Release 頁面。
- 第一版 CHANGELOG 要不要把 48 個 change 檔合併成幾條。
- 之後：CI 加 Linux 的 `run-all.sh`，全過才在 README 宣告支援 Linux。

## 測試

- 本機沙盒：`tests/loop/sandbox.sh`，情境在 `tests/loop/CASES.md`。
- #23 init 互動流程（AskUserQuestion 確認後執行）還沒實測：第一次在真的 repo 跑 `/autoloop init` 時驗證。
- 腳本層情境由 `tests/loop/run-all.sh` 一次跑完，`release.sh` 與 CI 都呼叫它；之後：再用假 `claude`（`CLAUDE_BIN`）把工作者層的機制情境寫成自動測試，接進 CI。
- 發布前必跑沙盒的規則在 `changes/README.md` 與 `release.sh` 的 `tested:` 門檻，在別的資料夾改本 repo 時也一樣（只跑 `check.sh` 不夠）。

## 跨 repo 的輪次排隊（已做：整機槽位，2026-10-27）

做法在 `skills/autoloop/assets/RUNNER.md`「整機槽位」：`run-round.sh implement` 用 `~/.cache/autoloop/slot` 的 flock（共用 `LOCK_SH`、獨占 `LOCK_EX`，執行器程序持有到工作者結束；`waiting/<pid>` 票決定嚴格先來先跑）；預設共用，只有 PLAN 標題標 `[獨占]` 的項目那一輪獨占（`[共用]`、`LOOP_QUEUE_MODE` 可覆寫，`off` 不排）；決策輪不排。測試 `tests/loop/slot-cases.sh`（情境 74–78）。

還沒做、看需要再做：
- 排隊上限或等太久的通知（原建議：不設上限，等超過約 2 小時通知使用者）。目前主 session 看摘要的 `queued=` 才知道。
- 側欄標題看不出「排隊中」：等待發生在執行器裡，主 session 只看到這輪比較久。要顯示得加結束碼或讓主 session 讀 `check` 的 `machine=`。
- 決策輪與 `claude -p` 啟動本身的尖峰沒排；各 repo「負載高就停」的開場門檻要自己改成看 `LOOP_MACHINE_SLOT` 並等待重試（init 會建議）。
- 效能政策（每切片成本只記錄、成本翻倍才擋…）屬各 repo 的驗收條件，由使用者在該 repo 決定。

## 執行器換成 `claude --bg`（實驗記錄 2026-10-19）

問題：`claude -p` 回合結束程序就退出，工作者的背景子代理與背景指令跟著死，所以現在關背景、拉高 Bash 上限、要求全前景。`--bg` 是沒有終端機的完整 session，文件說背景工作會留著。在 skills repo 用 haiku/low 實測三個 `--bg` 工作者，結果：

- **背景指令會留著，而且列表看得出來**：工作者把 `sleep 45` 丟背景後結束回合，`claude agents --json` 在那 45 秒內一直是 `state=working status=busy`，sleep 結束、工作者被叫醒做完後才變 `done/idle`。和桌面 app 的 session 不同（app 的 session 丟背景後立刻顯示 idle）。執行器可以直接用 `state=done` 當「這輪結束」，不必再靠 LOOP-STATUS 行判斷有沒有做完（狀態行仍要取，當結果）。
- **參數**：`--model`、`--effort`、`--permission-mode auto` 生效（banner 顯示 Haiku 5.5 with low effort、auto mode on）；`--permission-prompts none`、`--max-budget-usd` 不報錯但看不出有沒有生效；`--session-id` **被忽略**（印 warning），改用 `claude agents --json` 回的 `sessionId`（前 8 碼就是 `--bg` 印的 id）找 transcript。工作者環境裡 `CLAUDE_EFFORT` 是空的（`-p` 有設），只影響靠它偵測強度的地方。
- **費用看不到**：transcript、`agents --json`、`~/.claude/jobs/` 都沒有任何 cost 欄位；只有 transcript 每則回覆的 usage（token 數），`claude logs` 是終端機畫面的 ANSI 傾印，不能解析。`-p` 的 `total_cost_usd` 本來就是用 token 乘單價算的，執行器自己加總 usage 乘單價即可，被拒次數與子代理統計則拿不到。
- **程序**：工作者是預先 spawn 的 `claude bg-spare` 程序被認領，pgid 等於自己的 pid，所以群組 kill 可用。Bash 工具的指令在另一個群組（和 `-p`、app session 一樣）。
- **`claude stop`**：殺掉 claude 程序本身，**不殺**它背景留下的指令（`tail -f /dev/null` 活著），sweep 仍然必要。`claude rm` 對 done 與 stopped 的 session 都能刪，`~/.claude/jobs/<id>` 一起清掉。做完的 session 在 rm 之前一直留在列表。
- 需要 workspace trusted（repo 本來就是）。agent view 是 research preview。

換法（協定一字不動，只改 run-round.sh）：啟動改 `claude --bg --name <角色-時間戳> --model --effort --permission-mode auto`，從輸出取 id；等待迴圈改成每 30 秒查 `agents --json` 的 `state`（working 就繼續，順便做停滯偵測；done/failed/stopped 就收）；結果從 transcript 取最後一行 LOOP-STATUS 與 usage 加總；收尾 `claude stop`、群組 kill、sweep、`claude rm`。implement.md、decide.md 裡「子代理一律前景」那段可以刪。待驗：`--max-budget-usd` 是否生效（不生效就用 usage 加總自己擋）、`state=blocked` 加 `waitingFor` 在卡權限時的樣子、連續多輪的穩定性。

## 其他

- `run-round.sh sweep` 會無條件刪掉 `.loop.lock`；主 session 開場的 sweep 若遇到別的程序（不是 run-round 啟動的）持有的新 lock 也會刪。確認是否要改成只刪過期的 lock。
