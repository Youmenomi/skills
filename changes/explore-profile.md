---
type: minor
tested: 114（rounds-cases.sh 新增 17 項，共 56 項；next-cases.sh 新增 2 項，共 131 項）；gates、slot、stall 全過
untested: init 第一次問模式、換模式時的檢查、收尾的設定表與 repo 規則表；resolve 處理 `[知會]` 行
real-run: 沙盒（harness 加「實驗目標」、慢的 full 級、一個項目 S-01，`LOOP_PROFILE=explore`，claude-opus-5-5 high，reviewer sonnet）一輪：只跑 slice 級，`full` 沒跑（沒有 `.full-ran`、gates.log 只有 slice）；PLAN 只寫一行 `- 有效：`；把實驗目標內的 S-02、S-03 直接加進 PLAN 並互標同輪、等你清單兩行 `[知會] 自加 …`、切片記錄有 `## 自加` 與排輪理由；審查檔標頭 `# Profile: explore`，reviewer 回「可證偽：—（探索模式不審判準措辭）」並核對自加項目在實驗目標內；`next=S-02+S-03`。63 秒、0.51 美元
---
探索模式：repo `env` 設 `LOOP_PROFILE=strict`（預設）或 `explore`。探索模式給實驗與原型用，只省每一輪的品質手續、不省會讓後面幾輪跟著錯的檢查：每輪只跑最快一級的 gate（依路徑加跑照做）、PLAN 項目與提案只寫一行 `- 有效：…`、指令檔新的「實驗目標」一節範圍內的新工作直接進 PLAN（等你清單記 `[知會]`，resolve 給使用者看過後刪）、reviewer 每輪照審但只抓擋路的問題（審查檔標頭 `# Profile: explore`，reviewer 從要審的檔案得知模式）、決策輪偏向可逆的選項、init 不建 visual-qa 與里程碑。安全機制兩者相同。執行器把模式傳給工作者，`check` 印 `profile=`，值不對時開輪結束碼 2、主 session 停下要求重跑 init。init 第一次問模式並一律明寫進 `env`（嚴謹也寫），之後照用；換回嚴謹時列出只有一行判準的 TODO 項目。新增 `run-round.sh settings`：從檔案讀出這個 repo 的所有 loop 設定，印成固定順序的一張表；init 收尾原樣貼它，加一張固定列的 repo 規則表，每次 init 的報告同一個格式、可以逐列比對。
