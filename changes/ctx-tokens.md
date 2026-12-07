---
type: minor
tested: 80（`ctx-usage.sh` 在桌面 app session 的 Bash 裡跑，`ctx=` 和 `get_usage` 的 `tokensUsed` 都是 113004）、82（next-cases.sh 157 項全過：門檻、`LOOP_MAIN_CTX` 覆寫與壞值、`--ctx 31%` 拒絕、沒帶 `--ctx` 用 transcript 的 token 數）、112（stall-cases.sh 52 項全過）；rounds-cases 79、gates-cases 70、slot-cases 80、disk-cases 20 全過；`tools/check.sh` OK
untested: 真工作者與主 session 的沙盒實跑（主 session 照新的〔量上下文〕帶 `tokensUsed`、工作者切片記錄只寫 `ctx=`）；300K／400K 合不合適
---
上下文門檻改成 token 數，不再是占視窗的百分比。主 session 原本是 `get_usage` 的 `percentUsed` 到 30% 就停，工作者是 transcript 用量占視窗 40% 就不再開新項目；現在主 session 用 `LOOP_MAIN_CTX`（預設 300000，可在 `.autoloop.json` 設），工作者用 `LOOP_WORKER_CTX`（預設 400000，原本是百分比）。原因：Claude 桌面 app 可以把自動壓縮的視窗設成 40 萬，設了之後 `percentUsed` 改以 40 萬為分母，30% 變成 12 萬就停；各模型的視窗也不同（mono-cd 的決策輪 `claude -p` 2.1.296 對 `claude-fable-5-2` 回報 `contextWindow` 200000，那一輪在約 16.5 萬時被自動壓縮一次）。門檻在意的是上下文長了規則容易被忽略，看的是絕對長度。

主 session 的〔量上下文〕改帶 `get_usage` 的 `context.tokensUsed`；`next --ctx` 收 token 數，`check` 的 `ctx=` 也改成 token 數（transcript 最近一次請求的大小，和 `tokensUsed` 相同），摘要與停止原因寫成 `ctx=312k`、`上下文 312k`。`LOOP_MAIN_CTX` 不是 1000 以上的整數時 `next` 回 stop 說明。`ctx-usage.sh`／`agents/claude-ctx.sh` 的參數改成 token 門檻（預設 300000），輸出拿掉 `window=`、`pct=`。不再需要視窗大小，所以拿掉 `LOOP_CTX_WINDOW`、執行器每輪記下的 `.autoloop/ctx-window` 與 agent 轉接函式 `agent_ctx_window`（Codex 轉接少一個要做的函式）；啟動行的 `ctx-window=… worker-ctx=40%` 改成 `worker-ctx=400000`；`LOOP_WORKER_CTX` 不是 1000 以上的整數就結束碼 2。`settings` 表多 `LOOP_MAIN_CTX` 一列、拿掉 `LOOP_CTX_WINDOW`。既有 repo 留著的 `.autoloop/ctx-window` 不再被讀，可以刪。
