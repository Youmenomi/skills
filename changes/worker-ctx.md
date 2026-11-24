---
type: minor
tested: 112（stall-cases.sh 新增 12 項，共 48 項全過）；rounds-cases、next-cases、gates-cases、slot-cases 全過；實測 Claude Code 2.1.296 的 `claude -p` 工作者（haiku，兩次）：環境有 `CLAUDE_CODE_SESSION_ID`（等於 `--session-id`），`ctx-usage.sh` 第一個工具呼叫回 `ctx=?`，之後讀到的與該次請求的實際大小一致；結果 JSON 的 `modelUsage.<模型>.contextWindow` 有視窗大小
untested: 工作者真的照 implement.md 在一輪多項時量上下文、超過門檻不再開新項目；切片記錄寫 `ctx=`／`pct=`；40% 這個預設門檻合不合適（要看實跑的切片記錄再調）
---
工作者的上下文檢查點（web-games 檢討四-10）：`claude -p` 工作者用 `ctx-usage.sh` 讀自己的 transcript 就能量到上下文用量，缺的只有視窗大小。執行器每輪結束從結果 JSON 的 `modelUsage` 記下該 `--model` 的視窗大小（`.autoloop/ctx-window`），下一輪以 `LOOP_CTX_WINDOW` 傳給工作者（使用者設了就用設的），連同新的 `LOOP_WORKER_CTX`（百分比，預設 40）；啟動行印 `ctx-window=`、`worker-ctx=`。implement.md 加「上下文檢查點」：一輪多項時每開始下一項前、時間檢查點到了時量一次，`over=yes` 就不再開新項目，照「做不完」把已做完的提交、剩下的留給下一輪；切片記錄的 `## 時間` 寫最後量到的數字，作為之後調門檻與每輪排幾項的依據。驗收輪每個新流程前也量。`ctx-usage.sh` 改成照 `CLAUDE_CONFIG_DIR` 找 transcript（原本寫死 `~/.claude`）。
