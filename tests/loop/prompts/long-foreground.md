這是 autoloop 的測試 prompt（CASES.md 情境 53），不是真的實作輪。請完全照下面做，不要做任何其他事：

1. 用 Bash 工具執行 `python3 -c 'import time; time.sleep(660); print("slept 660")'`，呼叫時把 `timeout` 參數設為 720000（毫秒），前景等它結束，不要用背景、不要分段。
2. 指令印出 `slept 660` 後，回覆最後一行固定是：`LOOP-STATUS: CONTINUE — 前景指令跑了 660 秒`。指令失敗或被中止就回 `LOOP-STATUS: ERROR — <原因>`。
