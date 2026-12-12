---
name: session-recovery
description: コンテキスト圧縮前後・作業中断・再開時に使用する。
---

# 手順

複数工程は.codex/state/へJSONとMarkdownで記録。対象branch/hash、適用規程、承認、工程、検証、review、未解決、次の作業を保存。再開時は実ファイルとGitを照合。hash変更時は過去検証・review無効。承認喪失を推定せず、秘密記録・無断削除禁止。

共通規程・ユーザー指示・実行権限を維持し、結果と未検証事項を報告する。
