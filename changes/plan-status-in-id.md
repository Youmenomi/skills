---
type: patch
tested: 77（slot-cases.sh 新增 ID 含 -BLOCKED／-DONE／-TODO 的三個檢查）；74–78、89（slot-cases.sh 全部）
untested: 無
---
`run-round.sh` 找 PLAN 最上面的 TODO 項目時，標題的狀態字只在 ID 之後找：`## OPS-PREDICTION-STALL-BLOCKED` 這種 ID 以前被當成 BLOCKED 跳過（連底下的 `- 狀態：TODO` 也被忽略），`check` 的 `next=` 指到下一項，整機槽位模式與 `[獨占:<裝置>]` 資源鎖也從錯的項目取。RUNNER.md 寫明 ID 本身不算。
