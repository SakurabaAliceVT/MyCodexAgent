# .NETテスト（CT1・CMK1・CQ1）
xUnit/NUnit/MSTest順位なし、混在原則回避、Unity専用、製品/テストproject分離、AAA、対象名Test/Tests、lowerCamelCase、日本語説明、parameterized、fixture共有最小、独立性・順序依存禁止、安全並列、標準assert/例外、浮動許容誤差、async Task、固定待機原則禁止、dotnet test等、正常異常境界、必要時競合/deadlock、資源解放、無効化承認、失敗隠蔽禁止。
Moq/NSubstitute順位なし、FakeItEasy必要時、外部依存mock、対象mock原則禁止、過剰mock禁止、回数順序は仕様上必要時、DTO/値型実体、HttpMessageHandler/WireMock.Net、Testcontainers、本番同DB原則、InMemory/SQLiteはDB固有動作代用禁止、TimeProvider/乱数注入/一時dir、WebApplicationFactory/UI対応機構。
Microsoft.CodeCoverage/Coverlet、ReportGenerator、Line/Branch/Method等計測可能指標最終100%目標、未達理由と除外根拠報告、Stryker.NET/architecture test必要時。
