---
type: patch
tested: 82（next-cases.sh 153 項全過，117 段新增「壓縮」四項）
real-run: 沙盒 compact-1207，claude-haiku-5-5 low、上限 1 美元，一輪 26 秒約 0.02 美元。照 `next` 的輸出扮演主 session：`--start` 開第 1 輪（T-01）；輪次進行中寫 `stopAfterRound=compact`，`next` 回 `busy`、標題仍 `▶`；工作者 CONTINUE、commit efa96cc；`next --exit 0` 留摘要、回 `stop reason=使用者要壓縮`、標題 `⏸ loop compact-1207 · 等你 /compact（停在第1輪後），壓完說「繼續」`、`state:` 記下 lastSummary，`then:` 有固定最後一句；再跑一次仍是同樣的 stop；清掉 `stopAfterRound` 後開第 2 輪 T-02。`check` 本身仍看不出在等壓縮（round-running=no、stop=no、next=T-02），要看標題
untested: 81(d)（session 層，要真人開 `/autoloop run`、說「先壓縮一次」、打 `/compact` 再說「繼續」）
---
使用者在 run 主 session 要求「先壓縮一次」時不再停著不動、標題不改（web-games 第 572 輪：主 session 自己決定先不開輪、等使用者 `/compact`，沒跑 `next`、標題停在 `▶ … 進行中`、沒藍點沒推播；壓縮不開 turn，空轉一個多小時）。run.md「使用者指令」新增「壓縮」（列出常見說法）：`state stopAfterRound=compact` 再跑 `next`，輪次結束後 `next` 回 `stop`、標題 `⏸ loop <repo> · 等你 /compact（停在第 n 輪後），壓完說「繼續」`，對話最後一句固定說壓完要說「繼續」、不會自己醒；上下文門檻與「上下文被壓縮之後」寫明壓縮只有使用者打 `/compact` 做得到、壓縮本身不開 turn；壓縮後的重讀若由使用者的話觸發，第 4 步改為處理那句話（避免「繼續」先撞到 `stop` 又停一次）。鐵律：輪次結束一定先跑 `next --exit`；對不上任何指令又會讓 loop 停下的話照「停」做；停下四件事不再列舉情況，改成每次結束 turn 前的檢查：背景沒有任何 `bash $RR …`（輪次或 `wait-*`）在跑就是停著，不論原因、不論是 `next` 叫停還是主 session 自己覺得該停，標題都要是停下的樣式（`next` 沒給就寫 `⏸ loop <repo> · <原因>`，原本自寫的 `⚠` 改成 `⏸`），從進行中變停著的那一次做完改標題、藍點、推播、說明；`▶`／`🚦`／`⏳` 標題而背景沒在跑就是漏了。RUNNER.md 的能力表同步。
