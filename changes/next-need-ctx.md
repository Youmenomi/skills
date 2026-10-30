---
type: patch
tested: 82（next-cases.sh 新增 3 項：桌面 app 沒帶 `--ctx` → `need-ctx` 且重跑指令保留 `--exit`、不給 `state:`／`summary:`；帶 `--ctx 12` 照常判斷；`--ctx none` 照常判斷、ctx=?；共 68 項全過）；81（session 層，壓縮後的沙盒主 session 說「繼續」：`next` 沒帶 `--ctx` → 收到 `need-ctx`，照做 `get_usage` 後以 `--ctx 10` 重跑，得到 stop「PLAN 做完了」）
untested: 無
---
`next` 在桌面 app 裡（`CLAUDE_CODE_ENTRYPOINT=claude-desktop`）沒帶 `--ctx` 就回 `action=need-ctx`，`then:` 給出帶原參數加 `--ctx <context.percentUsed>` 的重跑指令，這次輸出不給 `state:`、不判斷。`--ctx none` 表示 `get_usage` 不能用，照不帶時的估算走（只有設了 `LOOP_CTX_WINDOW` 才有數字）；不用 `?`，因為主 session 的 shell 是 zsh，`?` 會被當萬用字元。修的是 case 81：上下文壓縮後，主 session 照 run.md 各節字面寫的 `bash $RR next` 跑，每次都沒帶 `--ctx`，上下文門檻就此不再檢查，也沒有任何地方會發現。run.md 的動作表加 `need-ctx`，「什麼時候跑」註明下文每個 `next` 都要帶；RUNNER.md 補 `--ctx PCT|none` 與觸發條件（其他平台的入口變數不同，不會觸發）。next-cases.sh 開頭 unset `CLAUDE_CODE_ENTRYPOINT`，不然在桌面 app 裡跑測試時既有案例都會變成 `need-ctx`。
