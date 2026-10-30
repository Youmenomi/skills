---
type: patch
tested: 82（next-cases.sh 新增 3 項：`main.json` 沒有 `appSessionId` 時停靠標記不帶 `app`、有就帶；`state` 回 `saved:`；共 74 項全過）；slot-cases.sh 55 項全過
untested: resolve 用 `app` 找主 session、`send_message` 叫醒它（session 層，下次停靠時開 resolve 看）；run 開場第 7 步 `state appSessionId=` 與分開跑 `next --start`（session 層）
---
case 84 測出兩件事，加上先前看出的 resolve 缺口。(1) 開場主 session 把 `state mainMismatch=` 和 `next --start` 串在同一條指令，`state` 自己印的 `state: {…}` 和 `next` 要照抄的 `state:` 行同一個前綴，它當成已經存過，沒照抄，`main.json` 少了 `round`、`sessionId`，第一輪摘要因此編成 `#0`。`state` 改印 `saved: <json>`，run-start 第 7 步要求 `next --start` 另外跑、`state:` 行照抄。(2) resolve 原本拿停靠標記的 `session`（CLI 的 UUID）去 `list_sessions` 對、`send_message`，桌面 app 工具不認這個 id。主 session 開場把 `get_session("self")` 的 `local_…` id 存成 `main.json` 的 `appSessionId`（純 CLI 清空），`next` 的停靠標記多帶 `app`；resolve 用它 `get_session` 確認、`send_message`，沒有才退回用 `list_sessions` 找，自己的標題明寫 `"self"`。(3) init 的 AGENTS 範本：「PLAN 無 TODO」停止條件補上有 RESOLVED 時先套用的例外（和 implement.md 一致）；`LOOP_CTX_WINDOW` 改寫成只有純 CLI 用。測試 harness 的 AGENTS.md 同步改成指向 `decide.md` 的決策政策（84 的主 session 依舊寫法兩次質疑決策輪用例外 1 決定 AUTH）。
