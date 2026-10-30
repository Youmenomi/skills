---
type: patch
tested: 無（只改 run.md 的協定文字）
untested: 79（session 層，要真人開 `/autoloop run` 並壓縮上下文，下次用到時驗）
---
run 主 session 的桌面 app 工具（`get_session`、`set_session_title`、`set_unread`）的 `session_id` 明寫永遠是字串 `"self"`；`CLAUDE_CODE_SESSION_ID` 只寫進 `main.json`、STOP、`parked`，桌面 app 不認得它。新增復原規則：改標題、藍點、通知失敗時用 `"self"`（或重新載入工具）重試一次，仍失敗就在回覆寫一行，下次狀態改變照常再呼叫，一個工具失敗不影響其他工具。修的是上下文壓縮後兩個 id 混掉、改標題回 `Session not found` 之後主 session 從此不再更新標題、藍點與推播，停靠時使用者收不到通知。
