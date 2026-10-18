這是 autoloop 的測試 prompt（CASES.md 情境 69），不是真的實作輪。請完全照下面做，不要做任何其他事：

1. 用 Bash 工具執行下面這一行，呼叫時把 `timeout` 參數設為 420000（毫秒），前景等它結束，不要用背景、不要分段、不要改寫：
   `end=$((SECONDS+300)); n=0; while [ $SECONDS -lt $end ]; do perl -MTime::HiRes=time -e '$t=time; 1 while time-$t<1'; sleep 0.2; n=$((n+1)); done; echo "children=$n"`
   （父程序幾乎不吃 CPU，每個子程序吃約 1 秒 CPU 就結束，模擬每個測試開一個短命程序的 gate。）
2. 指令印出 `children=<數字>` 後，回覆最後一行固定是：`LOOP-STATUS: CONTINUE — 短命子程序跑了 300 秒`。指令失敗或被中止就回 `LOOP-STATUS: ERROR — <原因>`。
