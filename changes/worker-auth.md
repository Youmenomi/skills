---
type: minor
tested: 132
untested: 133（從桌面 app 實跑一輪 api-key：要花真的 API 額度，等使用者同意）；拿掉 CLAUDE_CODE_ENTRYPOINT 對完整一輪（子代理、權限模式、transcript 位置）有沒有副作用還沒實跑；金鑰額度用完時工作者的錯誤與 next 的歸類沒測
---
新設定 `LOOP_WORKER_AUTH=inherit|api-key|subscription`（個人，`.autoloop/local.json`，init 問）：從桌面 app 開的工作者帶 `CLAUDE_CODE_ENTRYPOINT=claude-desktop`，`claude` 因此不用 `ANTHROPIC_API_KEY`、改扣訂閱。`api-key` 拿掉那個變數、沒金鑰就不開輪（結束碼 79）；`subscription` 拿掉金鑰變數。摘要加 `auth=`（從結果的 `credential_expires_at` 判斷）、`check` 加 `worker-auth=`（`claude auth status`，不發請求）；設定與實際不符時 next 通知並停；主 session 的摘要行在費用後標（金鑰）／（訂閱）
