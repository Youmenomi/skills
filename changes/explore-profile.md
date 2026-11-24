---
type: minor
tested: 114（rounds-cases.sh 新增 17 項，共 56 項；next-cases.sh 新增 2 項，共 131 項）；gates、slot、stall 全過
untested: 真的工作者照探索模式做（一行判準、實驗目標內直接加 PLAN 並寫 `[知會]`、只跑最快一級的 gate）；reviewer 照審查檔標頭放寬；init 第一次問模式、換模式時的檢查、收尾的設定表與 repo 規則表；resolve 處理 `[知會]` 行
---
探索模式：repo `env` 設 `LOOP_PROFILE=strict`（預設）或 `explore`。探索模式給實驗與原型用，只省每一輪的品質手續、不省會讓後面幾輪跟著錯的檢查：每輪只跑最快一級的 gate（依路徑加跑照做）、PLAN 項目與提案只寫一行 `- 有效：…`、指令檔新的「實驗目標」一節範圍內的新工作直接進 PLAN（等你清單記 `[知會]`，resolve 給使用者看過後刪）、reviewer 每輪照審但只抓擋路的問題（審查檔標頭 `# Profile: explore`，reviewer 從要審的檔案得知模式）、決策輪偏向可逆的選項、init 不建 visual-qa 與里程碑。安全機制兩者相同。執行器把模式傳給工作者，`check` 印 `profile=`，值不對時開輪結束碼 2、主 session 停下要求重跑 init。init 第一次問模式並一律明寫進 `env`（嚴謹也寫），之後照用；換回嚴謹時列出只有一行判準的 TODO 項目。新增 `run-round.sh settings`：從檔案讀出這個 repo 的所有 loop 設定，印成固定順序的一張表；init 收尾原樣貼它，加一張固定列的 repo 規則表，每次 init 的報告同一個格式、可以逐列比對。
