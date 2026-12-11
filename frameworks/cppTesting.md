# C++テスト（CT1・GT1）
AAA、独立性、順序依存原則禁止、tests/、実製品コードをリンク、privateは公開API経由、正常異常境界必須、必要時確保失敗、資源解放・競合/デッドロック検証、架空再現可能データ、時刻乱数注入、単体外部通信原則モック、結合実ライブラリ、CTest、Debug/Release、最終カバレッジ100%と未達報告、無効化事前承認、対応Sanitizer積極利用。
iutest/GoogleTest優先順位なし、混在原則回避。ASSERTは継続不能、EXPECTは継続可、Fixture、Parameterized積極利用、Typed必要時、Death Test対応環境で必要時、浮動小数点許容誤差。GoogleMock互換性確認、外部依存モック、対象クラス原則モック禁止、EXPECT_CALL仕様上必要な振る舞い、ON_CALL既定動作、StrictMock/NiceMock適切に使用、仕様上必要な順序のみ検証、カスタムMatcher可、過剰モック禁止。
