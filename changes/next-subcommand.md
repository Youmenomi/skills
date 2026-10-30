---
type: minor
tested: 82（新增，`tests/loop/next-cases.sh` 65 項）、83（session 層，由測試 session 驅動沙盒主 session 跑完：兩輪實作、決策輪 ASK_USER 停靠、回答寫入、停、繼續、PLAN 做完停下）；腳本層 slot-cases.sh（74–78，passed=55 failed=0）
untested: 9、11–17 等 run 主 session 的既有 session 層情境沒重跑
---
run 主 session 的每輪判斷搬進程式：新增 `run-round.sh next [--start] [--exit N] [--hold-timeout]`，轉呼叫新的 `assets/next.pl`。它只讀不寫，讀 `check`、最新一份工作者摘要、`.autoloop/main.json` 與停靠標記，印出下一步（`start`／`park`／`stop`／`close`／`wait-hold`／`clear-hold`／`parked`／`busy`／`retry-later`／`interrupted`／`reread`）、要寫的 `state:`、一行摘要（主 session 只補一句話）、標題、停靠標記內容與非停止通知（新增等你、連續非產品切片、連續被拒指令）；同樣的檔案狀態一定給同樣的答案。原本 run.md 裡的 16 列判斷表、挑角色、開輪預告、標題格式、輪次與各種計數（錯誤、上下文已通知、決策輪 STOP 重試、被拒連續輪數、處理過的摘要）都由它負責，主 session 不再自己套表或記數。開場的版本／build、ignore、模型檢查也併進 `next --start`；主 session 模型不符改記 `main.json` 的 `mainMismatch`，每輪摘要自動帶上。run.md 從約 27.8k 字元降到約 19.5k。83 實測後修正：PLAN 沒有 TODO、也沒有 RESOLVED 要套用時，開輪前就停（原本會開一輪空的實作輪）；主 session 三次都省略摘要行，改由 `then:` 開頭明寫先印出 `summary:` 整行；版本不符時 `then:` 不再叫主 session「收掉」（和 run.md 矛盾）；`next-cases.sh` 不再改動 skill 的 `BUILD`（原本會讓其他沙盒的標記失效）。新增 `--ctx PCT`：主 session 帶入 `get_usage` 的實際百分比。
