## agent 附註（Claude Code）

上面各點用的是不分平台的說法，在這個 agent 上照下面做：
- **指令檔**：目前資料夾的 `AGENTS.md`，沒有就是 `CLAUDE.md`。
- **子代理**：定義檔在 `.claude/agents/<名>.md`（reviewer、explorer、decider；visual-qa 只有有畫面的 repo 才有）。用 Agent 工具叫，一律帶 `run_in_background: false`，等它回來再繼續；Agent 工具的結果裡有花了多久、用了多少 token 就照抄。
- **單回合**：這是 `claude -p` 單回合執行，回覆一結束程序就退出，沒有人會叫醒你。執行器已把背景功能關掉（Agent 與 Bash 都沒有 `run_in_background` 可用）。
- **指令逾時**：Bash 呼叫的 `timeout` 是毫秒，不帶就是 10 分鐘；上限已拉到整輪的逾時，長 gate 在 Bash 呼叫帶足夠的 `timeout`。
- **寫檔**：腳本檔用 Write 工具寫，再另用一個 Bash 呼叫跑。
