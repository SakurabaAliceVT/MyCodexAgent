---
name: quality-gate
description: 製品とテストのcommit後の正式ビルド・テスト・静的解析時に使用する。
---

# 手順

対象hash・作業ツリーを確認し、必要なbuild/test/lint/format/coverageを実行。終了code、実測値、未達箇所、理由、未検証を記録。失敗は修正・新commit・再検証。閾値緩和や不正合格禁止。合格後独立review。OBS等の確定済み実機分担を維持。

共通規程・ユーザー指示・実行権限を維持し、結果と未検証事項を報告する。
