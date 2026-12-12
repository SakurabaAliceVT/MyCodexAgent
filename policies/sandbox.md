# Sandbox・Approval（CX11）
標準workspace-write、on-request、network許可（共通外部送信・依存・Git規程内）、full accessはユーザー明示指定時のみ。調査/reviewer読み取り専用、設計は設計文書のみ、実装は作業folder内、testRunnerはbuild/test必要権限のみ。親の権限を超えない。恒久command許可は明示承認。実行環境制約とユーザー承認を区別し、迂回禁止。

現行CodexではSub Agentは親sessionのsandbox/approvalを継承し、個別Agent TOMLで別sandboxを強制できない。reviewer/securityReviewer/researcher等は編集・書込・状態変更禁止を指示し、統括が対象commit・差分・実行結果を確認する。これはOS-level read-only強制の代替保証ではない。技術的強制が必要で実現不能な場合は制約を明示し、必須検証を無断省略しない。

Windows Sandboxの実装選択・Private DesktopはCodex標準、初期権限要求はユーザー判断、通常管理者権限禁止基本。Reviewer書込は実行前後差分等で確認し、検出時はレビュー無効・原因確認後新Reviewerで再実施。再委譲検出は規程違反。差分確認はOS-level強制や全書込の検出保証ではない。
