# Sub Agent
独立レビュー担当は GPT-6 Luna High。実装担当から分離し、直接コードを修正させない。担当モデル・推論は以下の承認済み一覧に従う。指定モデルを無断代替しない。利用不能なら未レビューとして報告する。
調査・要件・設計・実装・テスト・セキュリティレビュー等を必要に応じて分担。独立作業は並列化し、同一ファイルの並列編集は禁止。委譲権限は統括の権限以下。統括は成果物確認・統合・品質・完了判定に責任を負う。

## CX5〜8 承認済み構成
全担当GPT-6 Luna。requirements High（必要時）、architect High（積極）、specification Medium（積極）、researcher Medium（必要時）、implementer Medium（統括判断）、testDesigner High（積極）、testImplementer Medium（統括判断）、testRunner Low（統括判断）、debugger High（複雑時）、securityReviewer High（セキュリティ関連変更必須）、reviewer High（独立レビュー必須）、documenter Medium（統括判断）、gitOperator Low（統括判断）。各名称は担当責務を表す。最大同時6、再委譲禁止、独立調査積極、責務分離設計可、独立file/機能のみ並列実装、仕様確定後製品/test並列可、複数review必要時、commit/push統括一元管理、不要agent終了。正式モデル識別子・設定実装は対応環境確認後、無断代替禁止。
