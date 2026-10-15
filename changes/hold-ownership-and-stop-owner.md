---
type: minor
tested: 1（opus，誤觸發但完整跑過）、2、6、7、18、30、38、43、45、49、50、52
untested: 3、10（逾時與中斷路徑本次沒改）；11、44、46、47、48、51（要真人開 run／resolve／init session，下次用到時驗）
---
暫停標記認主與安裝識別：resolve 收齊所有決定後才放 `.autoloop/hold`，寫入前與放下 STOP 後都以 `check` 的 `hold-session` 確認標記還是自己的，不是就不寫、重放再等；主 session 在輪次空檔看到標記只等固定 10 分鐘，到期而 `stop=no` 就清掉標記繼續、不通知，否則通知並停；任何角色不刪別人的 hold 或 STOP，init 不用 hold、不用 STOP。STOP 內容一行 `by=resolve|run|decide|supervisor session=<id> at=<ISO> …`，`check` 的 `stop=` 印 `no|user|resolve|run|decide|supervisor|other`、多印 `hold-session=`。新增 `BUILD`：`install.sh`／沙盒在安裝時寫入，`init` 記進 `.claude/autoloop.json` 的 `build`，`run-round.sh` 開輪前要求 `version` 與 `build` 都和標記相同，否則結束碼 77、主 session 通知並停，重裝 skill 就要重跑 init。 init 的選模型：`env` 六個模型／強度都已設好時只問一題「沿用目前設定？」，選沿用就不查官方說明、不問三題、六個鍵原樣保留。 工作者把子代理丟到背景就結束回合的失敗模式：`implement.md`／`decide.md` 規定子代理一律前景執行、回合結束等於程序結束；`run-round.sh` 沒有狀態行改記 `ERROR (no status line …)`，摘要多 `subagents=[spawned:N bg:N killed:N]` 與 `dirty=yes|no`；主 session 對 ERROR／TIMEOUT 且 `dirty=yes` 且 `new:0` 直接停靠等使用者，不再開下一輪。 執行器預設對工作者設 `CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1`（Agent 與 Bash 都沒有 `run_in_background`，單次 Bash 最長 10 分鐘），`LOOP_BACKGROUND_TASKS=1` 才打開；`check` 與啟動行印 `bgtasks=off|on`。
