# Mockito（JT6〜8）
MockitoExtension、Mockは外部依存、InjectMocksは依存明確時、Spy必要時、Captor詳細検証、STRICT_STUBS基本、lenient理由必要、Deep Stub原則回避。static/コンストラクターモックは必要時のみ、privateモック原則禁止、reset依存せず独立化、PowerMock等はMockitoで困難な場合のみ検討。
対象クラスは原則モック禁止。Repository/API/メール/通知/MQは単体でモック可、ファイルはモックまたはTempDir、時刻Clock注入、乱数固定シード/注入、DTO/Record/Entityは実オブジェクト、標準コレクション原則モック禁止。セキュリティの暗号署名検証は実処理、Validation検証は実Validator、DB結合は実DB優先。
when/thenReturn/thenThrow/doThrow、verify、回数は意味がある場合、never、仕様上重要な順序InOrder、過度に広いMatcher回避、ArgumentCaptor、必要時verifyNoInteractions、verifyNoMoreInteractions機械適用回避、内部実装に過剰依存しない。junit.md併読。
