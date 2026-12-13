# 執行器規格（RUNNER）

`run-round.sh` 是唯一的執行器，各平台共用。它本身（連同 `next.pl` 與工作者 prompt 的主檔）不含任何平台的寫法；平台差異只放在兩種轉接檔與一份附註：

- **agent 轉接** `agents/<名>.sh`：怎麼啟動這個 agent 的無頭工作者、怎麼看它有沒有進展、怎麼讀它的結果。`agents/<名>.md` 是接在每份工作者 prompt 後面的附註（子代理怎麼叫、指令逾時怎麼帶、指令檔是哪個）；`agents/<名>-ctx.sh` 量這個 agent 的 session 用了多少上下文。預設 agent 寫在 `agents/DEFAULT`。
- **OS 轉接** `os/<名>.sh`：程序群組、訊號、程序表、檔案時間、磁碟、鎖在這個作業系統上怎麼做。預設 `posix`（macOS、Linux），`LOOP_OS` 可指定別的。
- **互動 session 的能力表** `hosts/<名>.md`：init、run、resolve、audit 在這個 host 上用什麼工具做標題、推播、提問、量上下文（見第 3 節）。

加一個平台 = 照第 0 節的函式契約寫轉接檔，跑第 4 節的驗收清單；核心不改。`tools/check.sh` 會擋核心檔出現平台字眼。本文件其餘各節寫的是核心保證的行為，「Claude Code：…」這類括號是參考實作在那個平台上的做法。

## 0. 轉接檔的函式契約

**agent 轉接**（`agents/<名>.sh`，被執行器 `source`；輸入的變數：`MODEL`、`EFFORT`、`BUDGET`、`BGTASKS`、`BASH_MAX`、`ROOT`；可用 `os_*`）：

| 函式 | 做什麼 | 輸出 |
|---|---|---|
| `agent_bin` | 找這個 agent 的 CLI | 路徑；沒有就不印、結束碼 1（`check` 的 `agent=` 印 `missing`） |
| `agent_protected` | sweep 永遠不殺的程序 | 一行一個命令列片段（app、CLI 本身與它的輔助程序） |
| `agent_shell` | 工作者的指令工具跑在哪一種 shell | `zsh`、`bash` 或其他名稱（決定 prompt 的 `BASH-SHELL:` 行） |
| `agent_prepare` | 啟動前：工作者自己的環境（關背景功能、拉高單次指令上限） | 設 `AGENT_SID`（能事先指定 session id 就給，不能就留空，啟動後再補）與 `AGENT_BASH_MAX`（秒） |
| `agent_exec <prompt>` | 以 `os_group_exec` 取代目前的背景 shell，啟動工作者；照 `WORKER_AUTH`（`LOOP_WORKER_AUTH`）調整工作者的環境 | 標準輸出是結果（執行器導到 `.autoloop/logs/<ts>-<角色>.json`），stdin 已是 `/dev/null` |
| `agent_auth <inherit\|api-key\|subscription>` | 用那個模式啟動的工作者會用哪種方式登入，不發請求 | `api-key`、`subscription`、`missing-key`（api-key 模式而環境沒有金鑰）、`?` 或 CLI 自己的字；`check` 的 `worker-auth=` 與開輪前的檢查用它 |
| `agent_activity` | 工作者最後一次寫 transcript（含子代理）的時間 | epoch 秒，沒有就 `0`（停滯偵測的「模型有在動」訊號） |
| `agent_tool_tail <kill epoch>` | 停滯被殺時最後的工具呼叫 | 第一行 `LAST <一句>`，之後最多 10 行 `  <時間> [<來源>] <工具>: <內容> — returned｜no result, running <秒>s at the kill` |
| `agent_result <結果檔>` | 解析結果 | 一行 tab 分隔：`<is_error true|false> <被擋次數> <費用美元> <回合數> <子代理 spawned:N bg:N killed:N｜none> <計費 api-key｜subscription｜?> <LOOP-STATUS 行>`；最後回覆沒有狀態行就寫 `LOOP-STATUS: ERROR (no status line …)`；檔案不是結果就結束碼 1 |
| `agent_subagents_check` | 子代理定義檔的模型／強度和政策比對 | `none`｜`ok`｜`<名>:<欄位>=<實際>≠<預期> …`（`check` 的 `agents=`） |
| `agent_settings_rows <assets 路徑>` | `settings` 表裡屬於這個 agent 的列 | 子代理檔與允許規則各一列，格式同 `settings` 表 |

`agents/<名>-ctx.sh [門檻 token 數]`：呼叫者不是這個 agent 的 session 就結束碼 3、不印東西；是的話印一行 `ctx=<token>|? over=yes|no|unknown compacted=<n>|? model=… effort=… threshold=<token> agent=<名> session=<id>|none window-tool=yes|no`（`ctx` 是最近一次請求送出的 token 數，`over` 是有沒有到門檻，預設 300000）。門檻一律是 token 數、不是占視窗的百分比：host 回報的視窗會隨設定變（Claude 桌面 app 可把自動壓縮的視窗設成 40 萬），模型之間也不同，絕對長度才是品質要看的。`window-tool=yes` 表示這個 host 有自己量上下文的工具（主 session 呼叫 `next` 時必須帶 `--ctx`）。`ctx-usage.sh` 依序問每個 `-ctx.sh`，第一個認得的回答。

**OS 轉接**（`os/<名>.sh`，被執行器 `source`）：

| 函式 | 做什麼 |
|---|---|
| `os_group_exec <cmd…>` | 以 `<cmd…>` 取代目前的（背景）shell，並讓它成為新程序群組的首領；執行器用 `… &` 呼叫，`$!` 就是首領 |
| `os_alive <pid>`、`os_signal TERM|KILL <pid>`、`os_signal_group TERM|KILL <首領 pid>` | 程序在不在、送訊號給一個程序或整組 |
| `os_cmdline <pid>`、`os_ppid <pid>`、`os_pgid <pid>` | 命令列、父程序、程序群組（程序不在就空） |
| `os_cwds` | 這個使用者每個程序 `<pid> <cwd>` 一行（sweep 找 repo 底下的殘留） |
| `os_proc_cpu` | 每個程序 `<pid> <ppid> <CPU 秒>` 一行（停滯偵測的 CPU 帳） |
| `os_proc_list` | 每個程序 `<pid> <ppid> <經過時間> <CPU> <命令列…>` 一行（tail 檔的程序樹） |
| `os_loadavg`、`os_mtime <檔>`、`os_iso_utc <epoch>`、`os_disk_free_mb <路徑>`、`os_uuid` | 負載三個數、檔案修改時間（沒有就 `0`）、epoch 轉 ISO UTC、可用空間 MB、小寫 uuid |
| `os_try_lock <fd> shared|exclusive` | 對已開啟的 fd 做不阻塞的鎖；拿不到結束碼 1；拿到的鎖留在本程序 |
| `os_shell_probe` | 讓工作者查自己 shell 的一行指令（`BASH-SHELL: unknown` 時附上） |

設定與安裝狀態（核心讀，不分平台）：repo 根目錄的 `.autoloop.json`（追蹤；平的 JSON 物件，鍵是 `LOOP_*`）是這個 repo 怎麼跑的規則；`.autoloop/local.json`（同格式、不追蹤）是個人覆寫，蓋過前者；本程序環境裡已有的 `LOOP_*` 再蓋過兩者。執行器把讀到的每個 `LOOP_*` export 出去，工作者與 repo 自己的腳本拿到同樣的值。`.autoloop/install.json`（不追蹤）記這台機器 init 時的 skill `version`、`build`、`assets`。

## 1. 介面

```
<runner> <implement|decide|accept|sweep|check> [--model ID] [--effort L] [--stall SEC] [--wait-max SEC] [--budget USD] [--prompt FILE] [--stalled <輪>] [--milestone <ID>] [--periodic] [--soft SEC] [--round-max SEC] [--mode exclusive|shared|off]
<runner> state <key>=<value>...
<runner> next [--start] [--exit N] [--hold-timeout] [--ctx TOKENS|none]
<runner> wait-hold [--idle SEC] [--max SEC] [--poll SEC]
<runner> wait-parked [--max SEC] [--poll SEC]
<runner> wait-queue [--max SEC] [--poll SEC]
<runner> wait-long [--soft SEC] [--poll SEC]
<runner> gates [run <tier> [--covered-by <tier>,...] [--note TEXT] -- <command...> | due <tier> [<hours>h] | skip [<tier>]]
<runner> review-package [--since <tree>]
<runner> items <save <ID> -m MSG -- <path...>|drop <ID>|list|commit|reset>
<runner> settings
```

- repo 根目錄 = 目前目錄所在的 git 根目錄（可用 `LOOP_ROOT` 覆寫）。
- `implement` 用 skill 的 `implement.md` 當 prompt，`decide` 用 `decide.md`；`--prompt` 可換。`decide --stalled <輪>`（`<輪>` 是停滯被殺那個實作輪的 log 檔名，例如 `20261108-020301-implement`）在 prompt 最後加一行 `STALLED-CASE: <該輪 tail 檔的絕對路徑>`，決策輪照 `decide.md`「停滯案」判斷能不能續做；tail 檔不存在或不是 `decide` 就結束碼 2。主 session 只照 `next` 的 `then:` 帶它。
- 每個角色的 prompt 內文之後（`STALLED-CASE:`、`ACCEPT-MILESTONE:` 之前）加一行 `BASH-SHELL: <zsh|bash|unknown>`：工作者的 Bash 工具跑在哪一種 shell（`agent_shell`；Claude Code：`CLAUDE_CODE_SHELL`，沒設就是 `$SHELL`）。zsh 那行附上它和 bash 不同、最常踩到的兩點（沒加引號的變數不分詞、glob 沒符合就報錯），unknown 那行叫工作者自己查；兩者都指回 prompt 的「背景程序與腳本」。工作者自己看不出是哪一種，會照 bash 的習慣寫（web-games PERF-37：zsh 下 `for p in $SRV` 把兩個 pid 當一個字，服務收不掉，cleanup 的 `wait` 卡 30 分鐘被當停滯殺掉）。
- `accept`（里程碑驗收輪）用 `accept.md`，模型與強度和 `decide` 相同；`--milestone <ID>` 指定驗哪一個，沒給就用 `check` 的 `accept=`（第一個 DONE、有 `- 里程碑：`、`LOOP_ACCEPT_DIR`（預設 `docs/progress/accept`）底下還沒有 `<ID>.md` 報告的項目），都沒有就結束碼 2；prompt 最後加一行 `ACCEPT-MILESTONE: <ID>`，摘要的 `item=` 是那個 ID。它會建置並操作成品，所以和 `implement` 一樣排整機槽位（模式 `--mode` 或 `LOOP_QUEUE_MODE`，預設共用；資源 `--res` 或 `LOOP_QUEUE_RES`）。
- 模型與強度：`--model`／`--effort` 優先，否則 `LOOP_MODEL_IMPLEMENT`／`LOOP_EFFORT_IMPLEMENT`（或 `_DECIDE`）。**沒有後備預設**：兩者都沒有就印出缺哪個、請使用者跑 `/autoloop init`，結束碼 2。
- `LOOP_STALL`（秒，預設 1800：多久沒進展算停滯，見「隔離與終止」）、`LOOP_WAIT_MAX`（秒，預設 7200，小於 `LOOP_STALL` 就當成 `LOOP_STALL`：只有等待心跳、沒有真正進展最多撐多久，見「隔離與終止」）、`LOOP_BUDGET`（美元，預設 20，平台不支援費用上限就忽略並在 `check` 註明；這是忙著卻做不完的工作者的唯一上限，一定要帶）、`LOOP_BASH_MAX`（秒，預設 7200：單次前景指令上限）、`LOOP_SWEEP_PATTERN`（殘留程序名單，正規式）、`LOOP_BACKGROUND_TASKS`（設 `1` 才讓工作者有背景子代理與背景指令，預設關）、`LOOP_DISK_MIN`（預設 `5G`，也可寫 `500M`；只寫數字是 GB，`0` 關掉：開輪前 repo 所在磁碟的可用空間低於它就印 `DISK: only <可用> free on the repo's disk, LOOP_DISK_MIN is <門檻> …` 到 stderr、不開輪、結束碼 78；值看不懂就結束碼 2）、`LOOP_SCRATCH_KEEP`（預設 2）與 `LOOP_LOG_DAYS`（預設 30，`0` 不清；見「暫存與清理」）、`LOOP_QUEUE_MODE`（整機槽位的模式，`exclusive`｜`shared`｜`off`，預設 `shared`，一般不必設；見「整機槽位」）、`LOOP_MACHINE_DIR`（槽位目錄，預設 `$XDG_CACHE_HOME/autoloop` 即 `~/.cache/autoloop`，必須在本機磁碟）、`LOOP_GATE_IGNORE`（以空白分隔的 pathspec，預設 `docs`）、`LOOP_GATE_REUSE_MAX`（小時，預設 24），後兩個見 `gates`。
- `LOOP_WORKER_AUTH`（個人設定，放 `.autoloop/local.json`）：工作者扣哪一邊。`inherit`（預設）照環境原樣；`api-key` 只用 API 金鑰；`subscription` 只用 agent 自己的登入。工作者的環境怎麼調是轉接檔的事（`agent_exec`），執行器只在開輪前問 `agent_auth`：模式不是 `inherit` 而答案不同（含 `missing-key`）就印 `AUTH: …` 到 stderr、不開輪、結束碼 79，**不默默改扣另一邊**；值看不懂就結束碼 2。這是從行為量出來的，agent 升版可能改變，所以摘要的 `auth=` 與 `check` 的 `worker-auth=` 一定要回報實際情況。
- 結束碼：`0` 工作者已結束（結果看摘要）；`75` 另一輪在跑；`76` 暫停中（見下）；`77` 版本或 build 和 repo 標記不符（見下）；`78` 磁碟可用空間低於 `LOOP_DISK_MIN`；`79` 工作者不會照 `LOOP_WORKER_AUTH` 登入（見下）；`124` 停滯被終止；`130` 被中斷；`2` 參數錯誤或缺檔；`1` 只有 `wait-hold`／`wait-parked` 用：等到逾時標記還在，`wait-queue` 用：到 `--max` 還在排隊；`3` 只有 `wait-queue` 用：這個 repo 沒有輪次在跑。

- `next`：run 主 session 的下一步。參考實作把自己的 `check` 輸出交給 skill 的 `next.pl`（`NEXT_CHECK`、`NEXT_ROOT` 環境變數），由它讀最新一份摘要、`.autoloop/main.json`、`.autoloop/parked`，印出 `next: action=…` 與 `state:`／`summary:`／`title:`／`then:` 等行；只讀不寫。`--ctx` 是主 session 自己量到的上下文 token 數（`none`＝量不到）；門檻是 `LOOP_MAIN_CTX`（token 數，預設 300000），值不是 1000 以上的整數就回 stop。`check` 的 `window-tool=yes`（呼叫者的 host 有自己量上下文的工具，例如 Claude 桌面 app 的 `get_usage`）時沒帶就回 `action=need-ctx`，因為一定量得到，沒帶只會是漏了這一步。`next.pl` 只依賴 `check` 的輸出格式與這些檔案；呼叫者的 session 取 `check` 的 `caller=`。

## 2. 必須保證的行為

**一個 repo 同時只有一輪**
- 執行狀態都放 repo 的 `.autoloop/`（必須被 gitignore；沒被 ignore 就印出原因、結束碼 2）：`round.pid`、`hold`、`parked`、`logs/`，主 session 另有 `main.json`。`STOP`、`.loop.lock` 留在根目錄，那是 repo 自己 harness 的檔案；harness 只看 `STOP` 存不存在，autoloop 的寫入者會在裡面放一行 `by=resolve|run|decide|supervisor session=<id> at=<ISO> …`，空檔或看不懂的內容一律當使用者放的。
- 開始時看 `.autoloop/round.pid`：裡面的 pid 還活著 → 印 `BUSY: …`，結束碼 75，什麼都不動。pid 已死 → 刪掉它和 `.loop.lock`（上一輪的執行器死了，它的 lock 必然是殘留）。
- 然後把自己的 pid 寫進 `.autoloop/round.pid`；結束時（任何結束方式）刪掉。

**版本與 build**
- skill 目錄的 `VERSION` 是 semver，只在發布時動；`BUILD` 由安裝程序（`install.sh`、沙盒）在安裝時寫入（`git describe` 加時間戳），每次重裝都不同。`/autoloop init` 把兩者寫進 repo 的 `.autoloop/install.json`（`version`、`build`、`assets`；不追蹤，每台機器各自）。
- `implement`／`decide` 開始前比對：`.autoloop.json` 或 `.autoloop/install.json` 不存在 → 結束碼 2、請跑 init；`version` 或 `build` 任一和 skill 不同 → 印 `MISMATCH: …`，結束碼 77，什麼都不建立。這就是「重新安裝 = 正在跑的 loop 在這輪結束後自己停」的機制，主 session 收到 77 就通知並停。

**暫停標記**
- `.autoloop/hold` 存在時，`implement`／`decide` 不啟動工作者：印 `HOLD: <標記內容>`，結束碼 76，什麼都不建立。`sweep`、`check` 照常。`.autoloop/parked`（主 session 停下等使用者時放的標記）只由 `check` 回報，不擋啟動。
- 這個標記由 `/autoloop resolve` 在收齊使用者的決定後放、寫完後刪（內容一行 JSON，`session` 是它的 session id）：它保證 resolve 寫入時沒有輪次在跑，也不會有新的一輪開始。主 session 在輪次空檔看到標記只等 10 分鐘，到期而 STOP 不是 resolve 放的就清掉它繼續；resolve 寫入前以 `check` 的 `hold-session` 確認標記還是自己的，不是就不寫、重放再等。

**整機槽位：同一台機器上的實作輪互相排隊**
- 同一台機器上多個 repo 的實作輪會搶 CPU，對負載敏感的 gate（效能量測）會因別的 repo 在建置而誤判。所以 `implement` 在啟動工作者之前先取得**整機**槽位，放在 `LOOP_MACHINE_DIR`（所有 repo 共用；目錄不同就各排各的）。兩種模式：`exclusive`（獨占：整機只有它一個實作輪，等所有共用輪結束才開始，跑的期間誰都不開）、`shared`（共用：可與其他共用輪並行，只在獨占輪在跑或在等時等待）。**預設共用**：只有 PLAN 標題標了 `[獨占]` 的項目（驗收含效能量測之類對負載敏感的檢查）那一輪獨占，其餘全部共用，不需要任何設定。`decide`、`sweep`、`check` 不拿槽位（不建置）。
- 模式的來源，優先順序：`--mode`（測試用）；PLAN 即將做的那一項（`check` 的 `next=`）標題裡的 `[獨占]`／`[共用]`（也接受 `[exclusive]`／`[shared]`），標題沒有就看該項目的欄位 `- 獨占：是`／`- 獨占：否`（也接受 `- exclusive: yes|no`；給標題整行就是 ID、驗證器會比對的 repo 用）；repo 設定的 `LOOP_QUEUE_MODE`（可選：`off` 讓這個 repo 不排、`exclusive` 讓每一輪都獨占）；都沒有就 `shared`。`off` 完全不拿，指名資源也不鎖（單一 loop 的機器，或目錄不能用）。其他值：結束碼 2。
- **指名資源**：同時只能給一輪用、但幾乎不吃 CPU 的裝置（實機手機、模擬器、外接硬體）。若用 `[獨占]` 鎖整機，別的 repo 只在建置的實作輪也得白等，所以另有指名資源：PLAN 項目標題的 `[獨占:<名稱>]`（也接受 `[exclusive:<名稱>]`、全形冒號；多個用逗號或頓號，例如 `[獨占:手機,模擬器]`），或欄位 `- 獨占：<名稱>…`（值不是是／否時就是名稱；括號裡的註記不算；名稱 `整機`／`machine` 表示整機也獨占，例如 `- 獨占：整機、手機`）。名稱轉小寫（ASCII）、去重、依字碼排序；只能是字母、數字、`_`、`.`、`-`（不能以 `.` 或 `-` 開頭），最多 8 個，其他：結束碼 2。來源優先順序：`--res`（測試用）；PLAN 即將做的那一項；repo 設定的 `LOOP_QUEUE_RES`（可選，每一輪都要的裝置）；都沒有就不鎖。每個資源一條獨立的隊伍：`$LOOP_MACHINE_DIR/res/<名稱>/` 下同一套 `slot`（永遠 `LOCK_EX`）、`waiting/`、`holders/`。整機模式照上一條另外決定：只標 `[獨占:手機]` 的項目整機仍是共用，和只在建置的輪並行；`[獨占]` 與 `[獨占:手機]` 一起標就兩個都鎖。**取鎖順序固定**：先依名稱順序拿資源，最後拿整機槽位；所有輪次都同一個順序，不會兩輪各拿一個互等；等裝置的輪手上沒有整機槽位，不會擋住後到的獨占輪。整機槽位的票在拿到資源之後才寫，所以它在整機隊伍的位置從那時算起。
- 實作方式（參考實作）：`$LOOP_MACHINE_DIR/slot` 一個檔，用 flock：共用拿 `LOCK_SH`、獨占拿 `LOCK_EX`，由執行器程序本身持有到工作者結束（程序死了核心自動放，不需要心跳、沒有殘留判定）。順序用票：每一輪在第一次試槽位**之前**先寫 `waiting/<pid>`（`since=` 微秒時間戳），只有**最舊的活票**可以試槽位（每 5 秒一次），其他人只看自己是不是最舊的；票的 pid 死了、或已經不是 `run-round.sh`（pid 被回收）就由看到的人刪掉。所以嚴格先來先跑：後到的共用輪排在等待中的獨占輪後面，沒有人餓死，也不需要另外的 gate 鎖。工作者程序**不得繼承**持鎖的描述子，資源的也一樣（殘留子程序不能把鎖帶走）。等待不是阻塞式 flock，而是每 5 秒非阻塞試一次，所以等待中看得到兩件事：`STOP` 出現（使用者放的，或新主 session 接手）→ 不啟動工作者，寫一行 `LOOP-STATUS: STOPPED — STOP (by=<誰>) appeared while waiting …` 的摘要、結束碼 0（主 session 照 STOPPED 處理，省一次工作者啟動，接手也不會卡在排隊上）；`.autoloop/hold` 出現 → 結束碼 76（resolve 要的空檔立刻給它）。等待期間被停止（TaskStop、訊號）：不啟動工作者、寫 `INTERRUPTED` 摘要、結束碼 130，不留任何記錄。拿到槽位後再看一次 hold（最後一次輪詢到拿到之間可能放了）；順手刪掉 pid 已死或被回收的 `holders/`、`waiting/` 記錄（含各資源的；`kill -9` 留下的），`sweep` 也會刪。等待中看到 STOP、hold 或被停止時，摘要寫明在等哪個（`the machine slot` 或 `resource <名稱>`），已拿到的資源隨執行器結束釋放。
- **定期 gate 自己拿獨占**：定期完整檢查不是 PLAN 項目，標不到 `[獨占]`，它的槽位以前跟著當輪最上面那個項目走，只有剛好落在標了獨占的項目時才獨占（cloudtick：Miri 的 900 秒逾時門檻在別的 repo 建置時失敗）。要獨占的是**對負載敏感的 gate 級別**（效能量測、有逾時門檻的測試），不是跑得久的級別，而且每個 repo 不同：只有 lint＋測試的完整 CI 不在乎旁邊有人在編譯。所以由 repo 用設定的 `LOOP_GATE_EXCLUSIVE` 宣告哪些級別要獨占，每項寫成 `<級別>[:<小時>h][:<切片數>]`（空白或逗號分隔，例如 `full:24h`），門檻照指令檔定期檢查的門檻寫；級別名本身可以含 `:`（`slice:lint`），所以只有結尾的 `<n>h`／`<n>` 算門檻。判斷和 PLAN 項目的標記一樣是**開輪前即時**做的（`queue_mode` 的 `gate_due`，讀 `.autoloop/gates.log`）：這一級已經在**目前這棵程式碼樹**上於 `LOOP_GATE_REUSE_MAX` 內 PASS → 這輪 `gates run` 會沿用、不會真跑，不算到期；從來沒記錄過 → 到期；該級最後一次 PASS（任何樹）已超過 `<小時>` → 到期；那次 PASS 之後的 commit 數達到 `<切片數>` → 到期（一切片一 commit）；兩個門檻都沒寫時 `<小時>` 預設 `LOOP_GATE_REUSE_MAX`。到期就把這一輪的模式升成 `exclusive`（`LOOP_GATE_PERIODIC` 的級別除外：只有 `--periodic` 那一輪會跑它，見「定期完整檢查」），即使 PLAN 項目明寫 `[共用]`（gate 要什麼和項目要什麼無關）；`LOOP_QUEUE_MODE=off` 不升（那個 repo 根本不排隊）。沒宣告就完全照舊。判早了只是多等一次（工作者這輪未必真跑到那一級），判晚了會讓量測在共用機器上誤判，所以判準刻意寬鬆。`check` 的 `machine=[mode:… gate:<級別>:<原因>|none]` 顯示它看到什麼（原因：`never`、`age=<h>h`、`slices=<n>`）。
- 已知限制：模式看的是 `check` 的 `next=` 那一項，但工作者開場若先套用 RESOLVED 項目或插入「需求：」項目，實際做的可能是新插到最上面的那一項；它沒有標記就該是共用，這時拿到的可能是前一個最上面項目的 `[獨占]`（多等了一下，無害）；反過來新插的項目標了 `[獨占]` 而前一項沒有，這一輪會以共用跑它。要讓某個項目一定獨占，就在它插入時就帶標記。
- 顯示：拿不到就先印一行 `QUEUED: waiting for the machine slot (mode=<m>; held:<repo>/<mode>/<分鐘>min … waiting:<n>)`（`waiting` 含自己的票），然後每 5 秒再試；等資源時印 `QUEUED: waiting for resource <名稱> (held:… waiting:<n>)`。啟動行印 `slot=<exclusive|shared|off|none> queued=<秒>s res=<名稱,…|none>`（`none`＝決策輪；`queued` 含等資源的時間），摘要也印 `queued=`、`slot=`、`res=`。執行器另寫 `.autoloop/phase`（一行；寫暫存檔再改名）：開始等隊伍時寫 `queued pid=<執行器> role= since=<開始等的 epoch> mode= res= for=machine|<資源名>`，工作者啟動後改寫 `running pid= role= since= mode= res= item= queued=<秒>s`（決策輪也寫，`mode=none`）；和 `round.pid` 一起刪。讀的人只在它的 `pid=` 等於活著的 `round.pid` 時才信。`check` 印 `machine=[mode:<這個 repo 下一輪會用的模式> held:<持有者們>|none waiting:<n>]`，持有者與等待者的記錄放 `holders/<pid>`、`waiting/<pid>`（內容 `repo=`、`mode=`、`pid=`、`since=` 各一行；`waiting/` 的 `since=` 是微秒，也是票的順序），pid 已死或不是執行器的一律略過。`check` 另印 `res=[none]` 或 `res=[<名稱> held:<持有者們>|none waiting:<n> | …]`（這個 repo 下一輪會鎖的資源與各自的隊伍），名稱不合規則印 `res=[invalid(<名稱>)]`。
- 工作者環境帶 `LOOP_WAIT_BEAT=<等待心跳檔>`（見「隔離與終止」）、`LOOP_SCRATCH=<本輪暫存目錄>`（見「暫存與清理」）、`LOOP_RUNNER=<執行器的路徑>`（`implement.md` 用它呼叫 `gates` 與 `review-package`）、`LOOP_ROUND_BASE=<開輪時的 HEAD commit>`（repo 的完成條件檢查用 `git diff --name-only $LOOP_ROUND_BASE` 判斷這一輪改了什麼，輪中已 commit 的也算進去；repo 還沒有 commit 時是空字串）、`LOOP_MACHINE_SLOT=<exclusive|shared|off>`（決策輪 `none`）與 `LOOP_MACHINE_RES=<名稱,…>`（這輪鎖住的資源，沒有就空字串），repo 的開場檢查可以據此分辨高負載是同機別的 loop（`exclusive` 時不可能）還是其他來源。停滯時間從拿到槽位才開始算，排隊不算進工作者的時間。

**啟動工作者**
- 以該平台的無頭（非互動）模式執行一個代理：prompt 是上面的檔案內容；指定模型與強度；不跳出任何權限詢問（沒人在看）；有費用上限就帶上；stdin 關閉。
- 預設關掉代理的背景功能（Claude Code：對工作者程序設 `CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1`，Agent 與 Bash 工具就沒有 `run_in_background`），因為單回合的工作者一結束回合，背景的子代理和指令都會跟著消失；`LOOP_BACKGROUND_TASKS=1` 才打開。`check` 與啟動行印 `bgtasks=off|on`。同時把單次前景指令的上限拉到 `LOOP_BASH_MAX`（Claude Code：`BASH_MAX_TIMEOUT_MS=<LOOP_BASH_MAX 毫秒>`、`BASH_DEFAULT_TIMEOUT_MS=600000`；呼叫端已設定的值優先），啟動行印 `bash-max=<秒>s`，長 gate 不必拆。
- 輸出要能取得：最後的回覆文字、是否錯誤、輪數、費用、被拒絕的工具呼叫數。原始輸出存 `.autoloop/logs/<時間戳>-<角色>.json`（不是 JSON 也照存），stderr 存同名 `.err`。

**隔離與終止**
- 工作者和它所有的子孫程序要在一個可以整組終止的單位裡（Unix：程序群組；Windows：Job Object）。
- 停滯：沒有固定的總時間上限：工作者連續 `LOOP_STALL` 秒（預設 1800）沒有任何進展才算停滯。進展＝它的 transcript（含子代理）有寫入，或它的子孫程序（Bash、gate、建置；不含代理程序本身）用了 CPU。每 30 秒左右取樣一次；Claude Code 上用 `--session-id <uuid>` 指定工作者的 session，transcript 就在 `~/.claude/projects/*/<uuid>.jsonl` 與同名目錄下。停滯就先溫和終止整組，幾秒後強制終止，結束碼 124。一直有進展的工作者不論跑多久都不終止；它的費用由 `LOOP_BUDGET` 擋、單一卡住的指令由 `LOOP_BASH_MAX` 擋。啟動行印 `item=<PLAN ID>|none|- stall=<秒>s wait-max=<秒>s budget=$<x> shell=<zsh|bash|unknown> session=<uuid>`。
- 等待心跳：`sleep` 型的等待（等負載、等裝置、等別人放鎖）不寫 transcript 也不吃 CPU。工作者環境帶 `LOOP_WAIT_BEAT=<檔案路徑>`（每輪一個，`.autoloop/wait-beat.<pid>`，開始前刪掉、結束時清掉），腳本等待時寫一行說明在等什麼；檔案的 mtime 比上次取樣新就算進展，但只延長到「上次真正進展（transcript 或 CPU）後 `LOOP_WAIT_MAX` 秒」：超過就照樣終止，摘要寫 `only wait heartbeats (LOOP_WAIT_MAX)`。所以誰都能寫這個檔也不會讓卡死的工作者永遠活著。
- 停滯時留下線索：終止前記下工作者的程序樹（pid、經過時間、CPU、命令）、1／5／15 分鐘負載、整機槽位的持有者與等待者、等待心跳的內容；終止後從工作者的 transcript（含子代理）取最後 10 個工具呼叫（開始時間、工具、命令或檔案前 200 字、有沒有結果、沒有結果的跑了多久；時間在終止那一刻或之後的結果是終止本身寫進去的，算沒有結果），連同 `git status --porcelain` 寫進 `.autoloop/logs/<時間戳>-<角色>.tail.txt`；摘要的狀態行帶最後那個工具呼叫、1 分鐘負載與 tail 檔路徑，不必打開 transcript 就看得出卡在哪。
- 執行器本身被停止（訊號、強制結束）時，工作者整組必須跟著結束。平台在強制結束時跑不了清理程式碼的話（例如 Windows），要把工作者的存活綁在執行器上（例如 Job Object 的 `KILL_ON_JOB_CLOSE`），不能留下還在改檔的孤兒工作者。被停止時能寫摘要就寫 `INTERRUPTED`，結束碼 130。

**每輪結束的清理（sweep）**
- 終止殘留程序：工作目錄在 repo 內（或平台拿不到工作目錄時，命令列含 repo 路徑），而且命令符合 `LOOP_SWEEP_PATTERN`（預設是建置、測試、伺服器類工具：vite、node、npm、cargo、python、playwright、瀏覽器、tail…）。
- 永遠不碰：執行器自己與它的祖先程序、呼叫端自己這個 job（例如 `<runner> implement | tail -1` 裡的 `tail`）、代理平台本身的程序、使用者的 shell 與編輯器。
- 路徑比對要完整：`/repo` 不能比到 `/repo-other`。
- 刪掉殘留的 `.loop.lock`。

**暫存與清理**（磁碟被 loop 自己的證據塞滿過：web-games 25 天 44G，下一輪工作者寫不出任何輸出，只留一行沒有線索的 ERROR）
- 工作者啟動前、量磁碟之前依序：`.autoloop/scratch/` 底下的目錄照名稱（時間戳開頭）只留最新 `LOOP_SCRATCH_KEEP` 個，其餘整個刪掉；`LOOP_LOG_DAYS` 大於 0 時，`.autoloop/logs/` 裡超過那麼多天的檔（`.summary` 除外：`check` 的 `round-cost=` 與 `next` 要讀）和 `.autoloop/review/` 裡超過那麼多天的檔刪掉。然後量可用空間（見 `LOOP_DISK_MIN`）。
- 建 `.autoloop/scratch/<時間戳>-<角色>/`，以 `LOOP_SCRATCH` 傳給工作者。工作者把能重建或只在本輪內要看的東西寫在這裡（`implement.md`、`accept.md`）。
- 寫完摘要後：`LOOP-STATUS` 是 `CONTINUE` 開頭就整個刪掉；其他結果（停止、錯誤、停滯、被中斷）只在它是空目錄時刪，留給 resolve 看。
- 輸出無法解析（`no JSON`）的摘要在括號最後加 `; disk=<check 的 disk= 值>`：工作者什麼都沒寫出來，最常見的原因是磁碟滿。

**摘要**（一行，同時印出並寫進 `.autoloop/logs/<時間戳>-<角色>.summary`）

```
<時間戳> <角色> <模型> exit=<n> <秒>s queued=<秒>s slot=<exclusive|shared|off|none> res=<名稱,…|none> turns=<n> cost=$<x.xx> auth=<api-key|subscription|?> is_error=<true|false> denials=<n> subagents=[spawned:<n> bg:<n> killed:<n>]|[none] dirty=<yes|no> item=<PLAN ID>|none|- killed=[<pid>(<命令前 30 字>) …][ lock=removed(<lock 內容>)] | LOOP-STATUS: …
```

- `LOOP-STATUS` 取工作者最後回覆裡**最後一行**以 `LOOP-STATUS:` 開頭的行。
- 找不到 → `LOOP-STATUS: ERROR (no status line: the worker ended its turn without reporting; result: <前 200 字>)`：工作者沒交代就結束回合（典型是把子代理丟到背景），這是錯誤不是未知；輸出無法解析 → `LOOP-STATUS: ERROR (no JSON; exit=<n>; stderr: <前 200 字>; disk=<可用空間>)`；停滯 → `LOOP-STATUS: STALLED (no progress for <LOOP_STALL>s; killed after <秒>s; last: <工具> "<命令前 100 字>" (no result, running <秒>s at the kill); load=<1 分鐘負載>; tail=.autoloop/logs/<…>.tail.txt)`，只剩心跳而超過 `LOOP_WAIT_MAX` 時括號開頭是 `no progress for <LOOP_WAIT_MAX>s, only wait heartbeats (LOOP_WAIT_MAX)`。`item=` 是實作輪開始時 `check` 的 `next=`（決策輪 `-`），主迴圈用它分辨同一項目是不是連續第二次停滯。
- `subagents=`：平台有子代理統計就印 `spawned`（啟動數）、`bg`（背景啟動數）、`killed`（各種原因被殺的總數），沒有就 `none`。`dirty=`：工作者結束後 `git status --porcelain` 有沒有輸出。主迴圈用這兩個欄位加 `check` 的 `open` 判斷工作者是不是沒交代就死了；停滯被殺、留下半成品的實作輪，同一項目第一次交決策輪（`decide --stalled`）判斷能不能續做，連續第二次才停下等使用者。
- `auth=`：這一輪實際扣哪一邊（`agent_result` 的計費欄，從結果判斷，不是看設定）。`LOOP_WORKER_AUTH` 是 `api-key` 或 `subscription` 而這一欄是另一邊 → 主迴圈通知並停，不重試。
- 主迴圈只讀這一行，所以格式必須一致。

**`sweep` 角色**：只做清理（含刪 `.loop.lock`、`.autoloop/round.pid`），印 `sweep: killed=[…]`，結束碼 0。

**`state` 角色**：只寫 `.autoloop/main.json`（run 主 session 的記錄），不開輪、不看標記與 hold、不需要代理 CLI。每個 `key=value` 合併進檔案：全是數字的存成數字、`true`／`false` 存成布林、`key=`（空值）刪掉該鍵、其他存成字串；`updatedAt` 一律補成現在的 UTC ISO 時間。先寫暫存檔再改名，讀的人不會看到半個檔。印 `saved: <合併後的 JSON>`（不用 `state:`，免得和 `next` 要主 session 照抄的那一行混淆），結束碼 0；沒有參數或參數不是 `key=value` 就結束碼 2。主 session 寫這個檔只用它，好讓每輪的固定動作都落在同一條允許規則內。

**`wait-hold`／`wait-parked`／`wait-round` 角色**：主 session 的三個背景等待，唯讀、不開輪、不看標記與 marker、不需要代理 CLI，存在的理由同 `state`：讓等待也落在同一條允許規則內。`wait-hold` 等 `.autoloop/hold` 消失（結束碼 0）；`max(標記 mtime, 開始等的時間)` 距今 600 秒沒更新、或共等 3600 秒標記還在，結束碼 1（從開始等起算，一個在長輪次裡早就放下的標記才不會在輪次剛結束時被判遺棄；它只回報、不刪標記，刪不刪由主 session 看 `stop=` 決定）。`wait-parked` 等 `.autoloop/parked` 消失（結束碼 0），86400 秒還在就結束碼 1。`wait-round` 等 `.autoloop/round.pid` 消失或指向已死的程序（結束碼 0），2400 秒還在跑就結束碼 1；只看、不殺、不碰 STOP（主 session 開場接手與 sweep 回 BUSY 時用）。每 20／30 秒看一次。`--idle`／`--max`／`--poll` 只給測試用，協定不改這些值。

**`wait-queue` 角色**：主 session 等自己的實作輪排完隊，唯讀。看 `round.pid` 與 `.autoloop/phase`：階段變成 `running` 結束碼 0；`--max` 秒（0＝不限，預設）後還在排隊結束碼 1；沒有輪次在跑結束碼 3（開始後 10 秒內不算，主 session 是剛把輪次丟到背景就呼叫它）。每 2 秒看一次。主 session 開輪後前景跑 `--max 20`：0 就標進行中；1 就標排隊中，再背景跑不限時的一次，排完被叫醒換回進行中；沒排隊的輪次不會多叫醒主 session。

**`gates` 角色**：實作輪的 gate 帳本，讓同一份程式碼每級 gate 只跑一次。不開輪、不看標記與 marker、不看 hold、不需要代理 CLI，只要求 `.autoloop/` 被 ignore（否則結束碼 2）。**程式碼樹**＝工作樹照 `git add -A` 會暫存的樣子（追蹤檔加未追蹤檔，尊重 `.gitignore`），扣掉 `LOOP_GATE_IGNORE` 的路徑與 `STOP`、`.loop.lock`，用一份暫存的 index 副本 `git write-tree` 算出雜湊；真正的 index、HEAD、工作樹都不動。沒有參數：印 `gates: tree=<雜湊> ignore=<pathspec> max=<小時>h`，接著每個在這棵樹上、`LOOP_GATE_REUSE_MAX` 小時內 PASS 過的級別一行 `pass: <級別> at=<ISO> age=<分鐘>m note=<…>`（每級只列最新一次，新的在前），一個都沒有就 `pass: none`。`run <級別> [--covered-by <級別>,…] [--note TEXT] -- <指令…>`：工作者的每條 gate 都經由它跑，查與跑是同一個動作，工作者沒辦法略過查詢或先跑後查（情境 87：只被告知「先查再跑」的輕量工作者先跑了 gate）。這棵樹已有同一條指令的 `<級別>` PASS（同一個級別名跑的是別的指令不算：一輪多項時各項自己的 gate 用同一級也都會照跑），或 `--covered-by` 任一級的 PASS（不論它跑的是什麼）→ 印 `gates: reuse <級別> — <那一級> passed on this code tree at=<ISO> (<分鐘>m ago) note=<…>; not running: <指令>`，不執行，結束碼 0；否則印 `gates: run <級別> tree=<雜湊>: <指令>`，直接執行指令（不經 shell，參數原樣），結束碼照傳。結束碼 0 而且跑完後程式碼樹沒變，才在 `.autoloop/gates.log` 追加 `<雜湊> <級別> <epoch> <ISO> [<note> ]| <指令前 200 字>` 並印 `gates: recorded <級別> tree=<雜湊>`；樹被 gate 改了（例如格式化）印 `… passed but not recorded — the gate changed the code tree …`；非 0 印 `gates: <級別> FAIL (exit <n>), not recorded`。沿用的不再記。級別是一個 `[A-Za-z0-9_.:-]+` 名稱、`--covered-by` 是這種名稱的逗號清單，格式不對、缺 `--` 或 `--` 後面沒有指令都結束碼 2，不算雜湊、不執行、不記錄；note 的換行換成空白。哪一級包含哪一級由 repo 的指令檔決定，執行器只記錄與比對。

**`review-package` 角色**：reviewer 的審查檔，由腳本產生，writer 只交路徑、不描述自己的改動。和 `gates` 一樣不開輪、不看標記與 hold、不需要代理 CLI，要求 `.autoloop/` 被 ignore。工作樹照 `git add -A` 會暫存的樣子算出樹的雜湊（同 `gates` 的做法，但**不扣** `LOOP_GATE_IGNORE`，reviewer 也要看文件；只扣 `STOP`、`.loop.lock`），寫一個檔到 `.autoloop/review/`：標頭（起點、樹的雜湊、HEAD 的一行 log、是整個切片還是只有修正）、`## Files`（`--name-status`）、`## Stat`、`## Diff`（`-U10`）。沒有參數：起點是 HEAD，未追蹤檔以新增的形式出現；`--since <tree>`：起點是先前某次印出的樹，只含之後的修正（複審用），不是樹的雜湊就結束碼 2。印 `review-package: wrote <路徑> from=<起點> tree=<雜湊> files=<n> bytes=<n>`；和起點沒有差異印 `review-package: nothing to review — …`，結束碼 3。真正的 index、HEAD、工作樹都不動。

**時間檢查點**：`LOOP_ROUND_SOFT`（分鐘，預設 60，0 關掉）傳給工作者當 `LOOP_ROUND_SOFT`，連同 `LOOP_ROUND_START`（開始的 epoch 秒），工作者照 `implement.md` 到點停下判斷；`wait-long` 是主 session 的背景等待：這個 repo 的實作輪跑滿 SOFT 就印一行 `wait-long: over <分>min — <round-phase>`、結束碼 0，沒有輪次（10 秒寬限後）、正在跑的不是實作輪或 SOFT 是 0 → 3。`LOOP_ROUND_MAX`（分鐘，預設 0＝不設）：輪次跑滿就當停滯殺掉（同一套 tail 檔、結束碼 124、摘要 `STALLED (over the round cap LOOP_ROUND_MAX …)`），不管有沒有進展。測試用 `--soft`／`--round-max` 以秒覆寫。啟動行印 `soft=<秒>s cap=<秒>s`。

**上下文檢查點**：工作者自己量上下文用量（`ctx-usage.sh`，由 agent 的 `-ctx.sh` 找到工作者自己的 session；Claude Code：讀 `CLAUDE_CODE_SESSION_ID` 的 transcript，`claude -p` 會把它設成執行器給的 `--session-id`）。`LOOP_WORKER_CTX`（token 數，預設 400000，1000 以上的整數）原樣傳給工作者，作為不再開始新項目的門檻；不需要知道視窗大小。啟動行印 `worker-ctx=<token 數>`。實測（Claude Code 2.1.296）：工作者第一個工具呼叫時 transcript 還沒有 usage，回 `ctx=?`；之後每次讀到的都是送出這個工具呼叫的那一次請求的大小，數字準確。子代理的用量不算在工作者的 transcript 裡。

**模式**：`LOOP_PROFILE`（`strict` 預設、`explore`）原樣傳給工作者；開輪角色遇到其他值結束碼 2。`check` 印 `profile=strict|explore|invalid(<值>)`。`review-package` 的審查檔標頭多一行 `# Profile: <模式>`（explore 時註明照 reviewer 範本的「探索模式」審），reviewer 從它要審的檔案就知道模式，不靠 writer 轉述。啟動行印 `profile=<模式>`。兩種模式的執行器行為完全相同，差別只在提示檔。

**`settings` 角色**：唯讀，印一張 Markdown 表（`| 設定 | 值 | 來源 | 說明 |`），列出這個 repo 的所有 loop 設定，固定順序：`LOOP_PROFILE`、三個角色的模型與強度、五個子代理覆寫鍵、時間與費用、上下文、gate、提案、整機槽位、清理、檔案位置，另有兩個角色的 agent（`LOOP_AGENT_IMPLEMENT`、`LOOP_AGENT_DECIDE`）；之後是設定裡不在清單上的 `LOOP_*` 鍵（「本 repo 自己的」）、`agent_settings_rows` 的列（子代理檔的模型／強度／工具、允許規則有沒有）、安裝狀態和 skill 一不一致。來源欄寫 `.autoloop.json`、`.autoloop/local.json`（蓋過前者）或「環境變數」（執行器讀檔之前環境裡就有的，再蓋過兩者）。沒設的列「預設」與預設值。表格內的 `|` 轉義成 `\|`。init 收尾原樣貼它，每次 init 的報告因此同一個格式，可以逐列比對。

**`gates due <級別> [<小時>h]`**：定期完整檢查到期了沒（預設 24h）：從沒 PASS → 到期；程式碼樹（扣掉 `LOOP_GATE_IGNORE`）和該級最近一次 PASS（或 `gates skip`）相同 → 不到期，再久都一樣；不同且那次已滿門檻 → 到期。

**定期完整檢查（`LOOP_GATE_PERIODIC`）**：`<級別>[:<小時>h][:<commit 數>]`，例如 `full:24h`。到期與否每次由 `check` 重算（規則同 `gates due`），印 `periodic=[tier:<級別> due:<never|age=<h>h|slices=<n>> mode:<m>]`、`[tier:<級別> ok mode:<m>]`、`[none]`（沒設）或 `[invalid(<值>)]`；`mode` 是那一輪會拿的整機模式。它不是清單上的一行，所以提醒不會不見、不會過期。工作者不自己跑：`implement --periodic`（只有實作輪；沒設或值不對就結束碼 2）在 prompt 最後加 `PERIODIC-GATE: <設定值>`，摘要的 `item=periodic:<級別>`；模式是 `LOOP_QUEUE_MODE`（預設共用），級別在 `LOOP_GATE_EXCLUSIVE` 裡就獨占，資源只有 `LOOP_QUEUE_RES`。`gates skip [<級別>]`（預設 `LOOP_GATE_PERIODIC` 的級別）：使用者說「這次不用」，把目前的程式碼樹記進 `.autoloop/gates.skip`（格式同 `gates.log`，但不算 PASS、不會被沿用），程式再改、從那時起又滿門檻才再到期。印 `gates: due <級別> <never|age=<h>h>`（結束碼 0）或 `gates: not due …`（1）。`LOOP_GATE_EXCLUSIVE` 的到期判斷用同一條規則。

**`items` 角色**：一輪做好幾個 PLAN 項目（SKILL.md「排輪」）時，讓每項的改動在唯一一次審查之後還能各自 commit。和 `gates` 一樣不開輪、不看標記、不需要代理 CLI，狀態放 `.autoloop/items/`。`save <ID> -m <訊息> -- <路徑…>`：這幾個路徑「工作樹對暫存區」的差異（未追蹤檔先以 intent-to-add 納入）存成 `NN-<ID>.patch` 再暫存，記一行順序；沒有差異結束碼 3。`drop <ID>`：先檢查該項的每個 patch 都能從暫存區與工作樹反向套用（任何一個不行就什麼都不改，結束碼 4），再反向套用、patch 移到 `dropped/`。`list`：依序列出。`commit`：清空暫存區，依序把每個 patch 套進暫存區並用它的訊息 commit（hook 照跑）；已經在 HEAD 的（writer 在 hook 退回訊息後自己 commit 了）跳過；印 `items: committed <ID> <hash>`，剩在工作樹的（審查修正、文件）由 writer 自己 commit。`reset`：忘掉記錄，不動暫存區與工作樹。

**`check` 角色**：唯讀，不殺程序、不建目錄、不動任何 lock。印一行：`check: version=<skill 版本> build=<BUILD 內容>|none marker=<安裝狀態的 version>/<build>|missing config=ok|missing root=<repo> … perl=ok|missing agent=[implement:<agent>:<CLI 路徑>|missing|no-adapter decide:<agent>:…] bgtasks=off|on round-running=no|pid <n> round-phase=[none|starting|queued <角色> mode:<m> res:<r> for:<machine|資源名> <分鐘>min ahead:<n> held:<持有者們>|none waiting:<n>|running <角色> mode:<m> res:<r> item:<ID> <分鐘>min queued:<秒>s] loop-lock=none|<分鐘>min-old stop=no|user|resolve|run|decide|accept|supervisor|other hold=none|<分鐘>min-old hold-session=none|<id>|unknown parked=none|<分鐘>min-old ignored=yes|no models=[implement:<模型>/<強度> decide:<模型>/<強度> main:<模型>/<強度>]（沒設的寫 unset；有子代理覆寫鍵 `LOOP_MODEL_<子代理>`／`LOOP_EFFORT_<子代理>` 時另列 ` <子代理>:<模型>/<強度>`，印實際生效的值，沒設的那一半沿用角色） profile=strict|explore|invalid(<值>) waits=[ok|<名稱>=<秒>≥stall:<秒>|≥wait-max:<秒> …] open=[new:N waiting:N halt:N] new-ids=[<new 的 ID 們>] resolved=N next=<PLAN ID>[+<PLAN ID>…]|none rounds=[<N>:<輪> …] accept=<ID>|none unblock=<ID>,<ID>…|none round-cost=[n:<N> p25:<分>min/$<費用> median:<分>min/$<費用>]|none pending=N answered=N dirty=yes|no disk=ok:<可用>|low:<可用><<門檻>|off|?|invalid(<值>) periodic=[tier:<級別> due:<原因>|ok mode:<m>]|[none]|[invalid(<值>)] worker-auth=<inherit|api-key|subscription>:<agent_auth 的答案>|invalid(<值>) ctx=<token>|? compacted=<n>|? reread=yes|no caller=<session id>|none window-tool=yes|no machine=[mode:<exclusive|shared|off|invalid(<值>)> held:<repo>/<mode>/<分鐘>min …|none waiting:<n>] would-kill=[…]`。`next` 是最上面的 TODO 加上緊接在後的同輪項目（PLAN 欄位 `- 同輪：<ID>、<ID>`，雙向認；同組的 DONE／BLOCKED 跳過，夾了別的項目就斷開），以 `+` 相連，執行器的 `item=` 與整機模式都看整組（任一項獨占就獨占、資源取聯集）；`rounds` 是還沒開始的輪數與各輪（TODO 項目照同樣規則分組）。`unblock` 是可以解除的 BLOCKED 項目：阻擋欄（`- 阻擋：`／`- blocked-by:`）點名的 ID（大寫字母開頭、帶 `-` 的字）全是 PLAN 裡已 DONE 的項目，而且沒有等使用者（沒有 NEEDS-USER 的 ID、沒有「等使用者」或 `NEEDS-USER` 字樣）；點名的 ID 不在 PLAN 裡（已刪、打錯、驗收 ID）就不解除，只放確定的。`next` 與 `rounds` 把它們當 TODO 算，實作輪開場改回 TODO、刪阻擋行，和進度檔一起 commit。`round-cost` 從 `.autoloop/logs` 取最近 20 個做完切片的實作輪（摘要的 `LOOP-STATUS: CONTINUE`、費用大於 0；只套用決定、「PLAN 沒有 TODO」的輪不算），印分鐘數與費用各自的 p25 與中位數：p25 約等於一輪的固定開銷（建置、gate、看圖、審查、記錄），排輪時「不併」要寫多付這麼多；中位數用來估一輪放不放得下（SKILL.md「排輪」）。一輪都沒有就 `none`。`pending` 是 STATUS「## 等你」底下的 `- [` 行，扣掉 `answered`：行內第一個 ID（`NU-12`、`UI-97` 這類）出現在 `.autoloop/hold` 的 `items` 裡的，代表使用者已在 resolve 回答、只等空檔寫入。`open` 解析 NEEDS-USER（預設 `docs/progress/NEEDS-USER.md`，可用 `LOOP_NEEDS_USER` 改；檔案不存在就印 `open=[missing]`、`new-ids=[]`、`resolved=0`，主 session 當作沒有項目，init 用它分辨「協定允許沒檔」和「路徑設錯」）：項目的狀態取標題行 ID 之後、括號（`（…）`、`(…)`）以外最後一個 `OPEN`／`RESOLVED`／`APPLIED`（標題文字裡出現 OPEN 不算，例如 `需求：OPEN API 文件 — RESOLVED` 是 RESOLVED）。狀態是 `OPEN` 的項目中，沒有 `- 等使用者：` 行的算 `new`；有的**只看冒號後第一個詞**（前面的 `*`、`` ` `` 略過）：`全停` 算 `halt`，`擋住` 算 `waiting`，兩者都不是算 `new`（交給下一個決策輪改寫），所以 `擋住 UI-4（不全停：OPS-9 可做）` 是 `waiting`；同一項有多行時看最後一行；項目範圍到下一個標題為止；`new-ids` 列出 `new` 那些項目的 ID（決策輪預告用），`resolved` 是狀態為 `RESOLVED` 的項目數（實作輪開場會先套用）。`next` 是 PLAN（預設 `docs/progress/PLAN.md`，可用 `LOOP_PLAN_FILE` 改）最上面一個狀態是 `TODO` 的項目 ID（標題第一個字串；`BLOCKED`、`DONE` 跳過）。狀態取標題行 ID 之後最後一個 `TODO`／`DONE`／`BLOCKED`（ID 本身不算：`OPS-X-BLOCKED` 這種 ID 不會被當成 BLOCKED；括號裡的是註記也不算：`— TODO（原 BLOCKED）` 是 TODO）；標題沒有狀態字的項目，取它底下的 `- 狀態：TODO`（也接受 `- status: TODO`）那一行；兩處都沒有的項目不算。沒有就 `none`（實作輪預告用）。`ctx` 是呼叫者這個 session 的上下文百分比（`ctx-usage.sh`；Claude Code 上讀 `CLAUDE_CODE_SESSION_ID` 的 transcript；拿不到就 `?`），`caller` 是它的 session id（認不出是哪個 agent 的 session 就 `none`），`window-tool` 照 `-ctx.sh` 的同名欄位，主 session 用它判斷上下文門檻，不必另外呼叫腳本；`ctx` 是 token 數（讀不到 transcript 就 `?`）；桌面 app 的主 session 改用 `get_usage` 回報的 token 數，帶給 `next --ctx`。`compacted` 是同一份 transcript 裡的壓縮次數；`reread=yes` 代表呼叫者就是 `.autoloop/main.json` 的 `sessionId`（主 session），而且壓縮次數比檔裡的 `compacted`（沒有就是 0）大；這時下面多印一行 `reread: …`，寫明要重讀哪個檔、恢復哪些欄位，因為需要它的協定正是被壓縮掉的那份。沒有 `main.json`、或呼叫者是別的 session（resolve）時一律 `no`。`waits` 找 repo 的等待上限：設定（環境、`.autoloop/local.json`、`.autoloop.json`）裡名稱含 `WAIT` 一字的數字（例如 `LOOP_LOAD_WAIT`；`_MS` 結尾的換成秒），≥ `LOOP_STALL` 的列出來（腳本等那麼久而沒寫心跳就會被當停滯殺掉；≥ `LOOP_WAIT_MAX` 的寫 `wait-max`，有心跳也會被殺），不是 `ok` 時下面多印一行 `warn: …` 說明；init 把它列進報告，run 開場提醒一次。`pending` 是 STATUS（預設 `docs/progress/STATUS.md`，可用 `LOOP_STATUS_FILE` 改）`## 等你` 一節底下以 `- [` 開頭的行數。實作輪回 `ASK_USER`、有未分流的 OPEN 而沒有全停項目時，`next` 先開一輪決策輪（查證與分流），不直接停靠。`machine` 見「整機槽位」：`mode` 是這個 repo 下一個實作輪會用的模式（含 PLAN 標記），`held`／`waiting` 是整機目前的持有者與等待者。`round-phase` 讀 `.autoloop/phase`，分辨這個 repo 的輪次是在排隊還是已經在跑：`starting` 是 `round.pid` 已在、階段還沒寫；`queued` 的 `held`／`waiting` 是它正在等的那條隊伍（整機或該資源），`ahead` 是那條隊伍裡比它舊的活票數；主 session 用它決定標題與回答使用者問狀況。`dirty` 是 `git status --porcelain` 有沒有輸出。`stop` 取 `STOP` 內容的 `by=` 欄位：沒有 `by=`（例如 `touch STOP`）是 `user`，有但不是上列值是 `other`（某個 writer 寫到一半）；`hold-session` 取 `.autoloop/hold` 的 `"session"`，沒有就是 `unknown`。init 診斷、run 主 session 挑角色與決定停不停、resolve 都用它。

## 3. 主迴圈需要的平台能力

`/autoloop run`（`assets/run.md`）除了執行器，還用到下面這些。平台缺哪個，就用右欄的替代做法，並在 init 報告裡講清楚體驗差在哪。

| 能力 | 用途 | 缺少時的替代 |
|---|---|---|
| 背景執行指令，結束時喚醒 session | 每輪啟動工作者後等它結束 | 前景執行並把工具逾時設得夠長（輪次沒有總時間上限，設平台允許的最大值）；或定時看 `.autoloop/round.pid` 是否消失（較耗上下文） |
| 停止背景指令 | 使用者說「立刻停」 | 寫 `STOP`（`by=run …`）後終止 `.autoloop/round.pid` 裡的執行器（執行器要能正確收掉工作者） |
| 有選項的提問介面 | init 選模型、確認需同意的項目；run 接手詢問 | 用文字列出選項，請使用者回覆編號 |
| 改 session 標題、未讀標記、手機推播 | 讓使用者一眼看出停了；不論原因，只要結束 turn 時背景沒有輪次或等待在跑就算停下，都要做 | `LOOP_NOTIFY_CMD` 或系統通知；都沒有就只在對話裡寫 |
| 知道自己的模型、強度、上下文用量 | 提醒換模型、上下文超過門檻（`LOOP_MAIN_CTX`，預設 30 萬 token）時停、被壓縮後重讀協定 | 用平台自己的用量顯示，把 token 數帶給 `next --ctx`；拿不到就用 `ctx-usage.sh` 讀 transcript，都沒有就略過門檻並在開場說明 |
| 允許規則（某指令不必核准就能跑） | 主 session 啟動執行器、寫 `main.json`（`state`）不被擋 | 平台的等價設定（注意比對方式：Claude Code 對整條指令字串做前綴比對，規則開頭必須和實際送出的指令一模一樣）；沒有就請使用者在第一輪手動核准並選「總是允許」 |
| 載入 skill（SKILL.md）與子指令 | `/autoloop init`、`/autoloop run` | 請使用者把對應章節貼進對話 |

loop 的設定與安裝狀態不分平台（`.autoloop.json`、`.autoloop/`）；允許規則與子代理定義檔是 agent 專屬，放在該 agent 自己的位置（Claude Code：`.claude/settings.json`、`.claude/agents/`），init 記在報告裡。

## 4. 驗收清單

用 `tests/loop/sandbox.sh` 建沙盒（`.sandbox/<name>/`，未追蹤），在 `.autoloop.json` 設 `LOOP_AGENT_IMPLEMENT`／`LOOP_AGENT_DECIDE`（新 agent）或 `LOOP_OS`（新 OS），至少逐項通過 `tests/loop/CASES.md` 的：

- 1 正常一輪、2 殘留程序、3 停滯、6 STOP 檔、7 並行（BUSY）、10 中斷、18 check 唯讀、49 check 分辨 STOP 與 hold 的主人、50 標記不符拒開輪、52 工作者把子代理丟到背景就結束、70 state 寫 main.json、71 wait-hold、72 wait-parked、86 gates、91 review-package、73 check 的 next／new-ids／resolved／ctx、74–78 整機槽位、89 指名資源（`tests/loop/slot-cases.sh` 用假的代理自動跑；換 agent 時用該 adapter 能接受的假代理（Claude 轉接：`CLAUDE_BIN=tests/loop/fake-claude.sh`））。
- 另外兩項只靠假的代理就能驗：用一支假的代理 CLI（照平台的無頭輸出格式印一段固定結果）確認摘要解析：有多行 `LOOP-STATUS` 時取最後一行、沒有狀態行記 `UNKNOWN`、輸出不是預期格式記 `ERROR`。
- 平台在強制結束時跑不了清理程式碼的話，額外驗：強制結束執行器後，工作者與它的子程序都已消失。

全部通過之前，不要在真的 repo 設定使用這個轉接檔。
