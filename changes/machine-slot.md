---
type: minor
tested: 74、75、76、77、78（`tests/loop/slot-cases.sh`，假工作者）；腳本層其餘情境與 73 的 `next=` 解析改走 `plan_next` 後待重跑
untested: 真工作者的實作輪在排隊後啟動（工作者層 1 的 `queued=` 版本）；init 建議在量效能的 PLAN 項目加 `[獨占]` 的流程（session 層）
---
整機槽位：同一台機器上多個 repo 的實作輪互相排隊，不再搶 CPU 讓對負載敏感的 gate 誤判。`run-round.sh implement` 啟動工作者前先取得 `LOOP_MACHINE_DIR`（預設 `~/.cache/autoloop`）裡的 `slot`：`shared`（預設）可與其他共用輪並行、`exclusive` 獨占整機；用 flock 由執行器程序持有到工作者結束，程序死了核心自動釋放，沒有心跳、沒有殘留判定；順序用票（`waiting/<pid>`，微秒時間戳，只有最舊的活票能試槽位）嚴格先來先跑，後到的共用輪不會插到等待中的獨占輪前面。模式來自 PLAN 即將做的那一項標題的 `[獨占]`／`[共用]`（驗收含對負載敏感量測的項目標 `[獨占]`，init 會找出來建議、PLAN 規則與提案核准都寫明），否則 repo `env` 的 `LOOP_QUEUE_MODE`（可選，`off` 不排），都沒有就共用，不需要設定；`--mode` 給測試用。等待是每 5 秒試一次槽位：期間看到 STOP 就寫 `STOPPED` 摘要、結束碼 0、不啟動工作者（接手不會卡在排隊上）；看到 hold 就 76；被停止就 130、`INTERRUPTED` 摘要；拿到槽位時刪掉 pid 已死或被回收的記錄（`sweep` 也會）。啟動行印 `slot= queued=`、摘要加 `queued=<秒>s`、`check` 加 `machine=[mode:… held:… waiting:n]`、工作者環境帶 `LOOP_MACHINE_SLOT`。決策輪、sweep、check 不拿槽位。新增 `tests/loop/fake-claude.sh`（假工作者，`CLAUDE_BIN` 指過去就能在腳本層跑實作輪）與 `tests/loop/slot-cases.sh`（情境 74–78 自動化）。
