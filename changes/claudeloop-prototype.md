---
type: minor
tested: claudeloop 1–16（tests/claudeloop/CASES.md；autoloop 的 CASES 不適用，autoloop 本身沒改）
untested: claudeloop 17、20–43（17 要使用者親口在弱模型 session 裡開強 session；其餘要在真的 repo 跑 init 與 run）
---
新增 `claudeloop`（試作）：autoloop 的桌面 app 版。主 session 是使用者的窗口兼總調度，開場用 `start_session` 開好一個工作者與一個顧問 session（長命、同資料夾；app 只在使用者親口說話的回合允許開 session），每輪 `clear_session` 洗掉對話再用 `SendMessage` 派工，用 `loop.sh watch --since` 當看門狗（以 `claude agents --json` 找人、transcript mtime 與子程序 CPU 判停滯、transcript usage 算 token 上限），只認工作者最後回覆的 `LOOP-STATUS` 行（回合結束不等於做完）；顧問 session 分流 OPEN 項目並寫 `.claudeloop/brief.md` 簡報，主 session 照貼給使用者、用 AskUserQuestion 問、在輪間寫入決定；沒有 hold／parked／round.pid，主 session 是唯一的輪間寫入者；上下文到 `CLOOP_CTX_MAX` 就停下通知使用者開新 session 接手，舊主 session 收掉自己的工作者與顧問。PLAN 項目新增可選的 `- 前置：` 與 `- 獨占：` 欄位（第一期只有前置生效），第二期做平行。
