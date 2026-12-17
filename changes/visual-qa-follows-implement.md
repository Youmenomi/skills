---
type: minor
tested: 104
untested: 135、64（init session 層，要真人開 `/autoloop init` 回答子代理那題，這次沒開；改到的只有 init.md 的文字與 check 的對應，腳本層的 `agents=`／`models=` 已由 104 自動驗）
real-run: 不需要：沒有改到 CASES.md「分層」工作者層那一欄的檔案（implement／decide／accept／reviewer.md、run-round.sh 的啟動、停滯偵測、清理、摘要）；visual-qa.md 內文沒變，只改了 check 用來核對的預設模型
---
visual-qa 子代理的預設模型改成跟實作輪，不再跟決策輪（web-games 回饋，2026-12-17）。visual-qa 照檢查清單逐項看圖，靠的是看得仔細，不是取捨；它和 writer 的獨立來自隔離（只拿看圖清單檔、工具只有 Read），不靠換模型；而且它通常是用量最大的子代理（web-games 實作輪花費約兩成、驗收輪約三成），跟著決策輪換成最強的模型時花費會一起漲。`check` 的 `agents=`（`agents/claude.sh`）與 `models=` 改以 `LOOP_MODEL_IMPLEMENT`／`LOOP_EFFORT_IMPLEMENT` 核對 visual-qa，`LOOP_MODEL_VISUAL_QA`／`LOOP_EFFORT_VISUAL_QA` 覆寫照舊；init 的角色說明、子代理提問（點明 visual-qa 用量最大、實作輪模型看圖較弱時建議個別指定）、政策句與 harness 規格一起改。既有 repo：visual-qa 檔還是決策輪的值時，升級後 run 開場會報 `agents=` 不符，直到重跑 init；init 不直接改，會在子代理那題列出換模型的變化，並多一個選項「跟角色走，visual-qa 維持目前的值」（寫成覆寫鍵，visual-qa 檔不動）。
