# changes/

改了 `skills/` 任何東西（skill 的 README 除外，見 [CONTRIBUTING.md](../CONTRIBUTING.md#readme)），就在這裡放一個 `<slug>.md`：檔頭宣告類型，接著一行說明（進 CHANGELOG）。

```markdown
---
type: patch
tested: 2, 18, 43
untested: 44（要真人開 run session，下次用到時驗）
---
run-round.sh 的 SWEEP_PATTERN 加入 cargo 與 rustc
```

`real-run:`（選填）寫沙盒裡真的工作者跑出來的結果：哪幾輪、用什麼模型、看到什麼、花多少；安裝到真的 repo 之前就要有（見 `tests/loop/CASES.md` 的「分層」）；有了也不代表可以裝：`./install.sh` 只在使用者當次明確說要裝之後才跑。`tested:` 列的是發布前實際在沙盒跑過的 `tests/loop/CASES.md` 情境編號（哪些要跑見那份檔案的「分層」表）；`untested:` 列相關但沒跑的，附原因。`tools/release.sh` 沒看到 `tested:` 就拒絕發布，`tested:` 會跟著進 CHANGELOG。

| type | 意思 |
|---|---|
| `patch` | 修復，行為更正 |
| `minor` | 新功能，向後相容 |
| `major` | 不相容，既有 repo 的 harness 或流程要跟著改 |

不論哪一種，發布後使用者都要重新安裝並在每個 repo 重跑 `/autoloop init`（`.claude/autoloop.json` 的版號必須和 skill 完全相同）。

規則：日常改動在 `dev` 分支；`tools/check.sh` 看到 skills 有改動但這裡沒有檔就 FAIL；main 上這裡必須是空的。發布順序固定：**先依 `tests/loop/CASES.md` 的分層表跑沙盒、把編號寫進 `tested:`，再跑** `tools/release.sh`（取最高的 type 升版、合併進 CHANGELOG、刪掉這些檔、commit、tag、fast-forward main），然後 `git push origin dev main --follow-tags`。在別的資料夾改這個 repo 時一樣，不要只跑 `tools/check.sh` 就發布。
