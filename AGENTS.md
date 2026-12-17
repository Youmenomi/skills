# AGENTS.md — skills repo

這個 repo 放 autoloop skill（`skills/autoloop/`）和它的測試（`tests/loop/`）。下面是改動這個 repo 時的固定流程，細節以連結的文件為準。

## 改動的流程

1. **分支與 change 檔**：日常改動都在 `dev` 分支。改了 `skills/` 底下任何東西（`README.md`、`README.zh-TW.md` 除外），就在 `changes/` 放一個 `<slug>.md`，格式見 [changes/README.md](changes/README.md)。`tools/check.sh` 會檢查有沒有放。
2. **腳本層測試**：跑 `bash tests/loop/run-all.sh`。它用假工作者，不發請求，約 10 分鐘。改到 `run-round.sh` 就全部跑；其他改動跑相關的 suite（例如 `run-all.sh next gates`）。
3. **真工作者沙盒（最常被忘的一步）**：改到 [tests/loop/CASES.md](tests/loop/CASES.md)「分層」表工作者層那一欄列的檔案，就要跑。那一欄包括 `implement.md`、`decide.md`、`accept.md`、`reviewer.md`，以及 `run-round.sh` 的啟動、停滯偵測、清理、摘要。跑的時機是回報「做完」或問要不要 commit **之前**：
   - 用 `tests/loop/sandbox.sh` 開沙盒。
   - 用真的工作者（`--model claude-haiku-5-5 --effort low --budget 1`）至少跑一輪涵蓋這次改動的情境。
   - 行為要靠工作者判斷的（例外、停止條件），再加一輪對照，確認沒有套用過頭。
   - 結果寫進 change 檔的 `real-run:`：哪幾輪、什麼模型、看到什麼、花多少錢。

   只跑 `run-all.sh` 不算跑過沙盒，因為它的工作者是假的。
4. **session 層**：改到 SKILL.md 中 run、resolve、init、audit 的段落時，照 CASES.md 能跑的情境跑。跑不到的寫進 change 檔的 `untested:`，附上原因。
5. **安裝**：只有使用者當次明確說要裝，才跑 `./install.sh`。核准過的計畫、「照做」、之前別次的同意都不算。安裝會換掉每個 repo 正在用的 build。
6. **發布**：照 changes/README.md 寫的順序：先跑沙盒，把跑過的編號寫進 `tested:`，再跑 `tools/release.sh`。
