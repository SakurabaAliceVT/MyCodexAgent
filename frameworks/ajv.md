# 実行時Validation（ZD1改訂）
Ajv第一選択、技術的に利用できない場合はZodを使用してよい。利用不能の理由を記録。対象環境対応安定版、API request・WS message検証必須、外部API response契約、設定/env起動時、form積極利用。JSON Schemaを基本とし対応draftを明示、必要に応じTypeBox等でTS型と整合・重複回避。型変換明示、coerceTypes等による意図しない変更回避、compile済みvalidator再利用、エラー形式統一、機密値非公開。独自制約は標準拡張、業務制約Service、認証認可代用禁止、FE/BE必要時schema共有、正常異常境界テスト。CSP等で動的コード生成が不可ならAjv standalone事前生成も検討し、安全設定を弱めない。AjvとZodを同一契約に無意味に重複利用しない。
