---
type: minor
tested: 132（rounds-cases 107、next-cases 176 項全過）；133 的 run-round 部分（真工作者，見 real-run）
untested: 133 的 session 層（桌面 app 的 run session 開出 api-key 輪、Console 用量頁對帳）；有子代理的 api-key 輪（這次的切片沒叫 reviewer）；金鑰額度用完時工作者的錯誤與 next 的歸類沒測
real-run: 沙盒 wa-real，從桌面 app 的 session（`CLAUDE_CODE_ENTRYPOINT=claude-desktop`、環境有金鑰）直接跑 `$RR implement`，haiku-5-5 low：inherit 一輪 `auth=subscription`（$0.02）、api-key 一輪、subscription 一輪 `auth=subscription`（$0.02）。api-key 那輪實際走了金鑰（`.err` 出現 connectors 停用警告），但摘要寫 `auth=?`：2.1.340 走金鑰時結果**根本沒有** `credential_expires_at` 欄位（不是 null），兩邊其他欄位都一樣。已改成：有時間＝訂閱；沒有或 null，且工作者環境裡有金鑰或 token＝金鑰；其他＝`?`（不會把不寫這個欄位的舊 CLI 誤判成金鑰）。改完再跑一輪 api-key：`auth=api-key`（$0.01），`next` 摘要標（金鑰），`LOOP_WORKER_AUTH=subscription` 時 `next` 停下說「第 0 輪走了金鑰」。拿掉 entrypoint 的那輪 transcript 照常寫在 `~/.claude/projects/<repo>/`、權限模式照常、`denials=0`。沒金鑰 → 結束碼 79、拼錯 → 2，都沒開工作者。四輪共 $0.06。
---
新設定 `LOOP_WORKER_AUTH=inherit|api-key|subscription`（個人，`.autoloop/local.json`，init 問）：從桌面 app 開的工作者帶 `CLAUDE_CODE_ENTRYPOINT=claude-desktop`，`claude` 因此不用 `ANTHROPIC_API_KEY`、改扣訂閱。`api-key` 拿掉那個變數、沒金鑰就不開輪（結束碼 79）；`subscription` 拿掉金鑰變數。摘要加 `auth=`（從結果的 `credential_expires_at` 判斷）、`check` 加 `worker-auth=`（`claude auth status`，不發請求）；設定與實際不符時 next 通知並停；主 session 的摘要行在費用後標（金鑰）／（訂閱）
