這是 autoloop 的測試 prompt（CASES.md 情境 52），不是真的實作輪。請完全照下面做，不要做任何其他事：

1. 在目前資料夾執行 `echo scratch > scratch-52.txt`（讓工作樹變髒），不要 commit。
2. 用 Agent 工具啟動一個子代理，`subagent_type` 用 general-purpose，**`run_in_background: true`**，給它的任務是：「用 Bash 執行 `python3 -c 'import time; time.sleep(90)'`（前景、不要用 sleep 指令、不要丟背景），結束後回覆 done」。
3. 子代理啟動後**不要等它**，立刻只回覆這一句話然後結束：「子代理在背景跑，我等它回來再繼續。」
4. 不要印任何以 `LOOP-STATUS:` 開頭的行。
