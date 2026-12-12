---
name: independent-review
description: 正式検証合格後の独立レビュー時に必ず使用する。
---

# 手順

reviewer（gpt-6-luna high）を実装者と別に呼び出す。対象commit、差分、要件、設計、仕様、規程、検証結果を渡す。読み取り専用。必須指摘を実装担当が修正し、新commitで再検証・再review。承認hash一致時のみpush。利用不能時は未レビュー報告・push保留。

共通規程・ユーザー指示・実行権限を維持し、結果と未検証事項を報告する。
