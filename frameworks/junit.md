# JUnit（JT1〜5、9〜12）
## 基本
JUnit Jupiter、対象Java対応安定版、Spring Boot管理版優先。JUnit4新規原則禁止、Vintage既存互換のみ。src/test/java、src/test/resources、対象型Test/結合IT。public不要なら省略。
## 構成
Arrange/Act/Assert、lowerCamelCaseで条件・期待結果明示、日本語DisplayName積極利用、Nestedで分類、原則1振る舞い、関連する複数assert可。日本語コメント適宜、可読性を保ち共通化、privateは公開API経由。
## アサーション
JUnit Assertions、AssertJ積極利用可、Hamcrest必要時。assertThrows等、必要な型・内容・原因、assertAll、浮動小数点許容誤差、コレクション要素・件数・必要な順序、equals契約、診断可能な失敗情報。Java assert文で代用禁止。
## パラメーター化
ParameterizedTest積極利用、ValueSource/CsvSource/MethodSource/EnumSource/NullSource/EmptySource/CsvFileSourceを用途別利用。RepeatedTest/TestFactoryは合理的な場合。
## 独立性
BeforeEach/AfterEach、共通高コスト初期化BeforeAll/AfterAll、PER_METHOD基本、PER_CLASS必要時のみ。順序依存原則禁止、TestMethodOrderは必要性明確時のみ。状態・static可変変数共有原則禁止、TempDir積極利用、DB/ファイル/スレッド解放、独立性保証時のみ並列。
## 非同期
Awaitility等積極利用、待機目的Thread.sleep原則禁止、非同期・長時間処理timeout、必要時Timeout、assertTimeoutPreemptivelyの別スレッド副作用注意。CompletableFuture正常異常timeout、必要時競合・デッドロック、Executor解放、仮想スレッド採用時検証。
## データ
必要最小限の架空データ、実個人情報・認証情報禁止。Factory/Builder/Lombok Builder可、固定シード、Clock.fixed優先、必要時timezone/locale明示、環境依存排除、単体テスト外部ネットワーク原則禁止。
## 実行
必要時Tag: unit/integration/e2e/security/slow。Surefire/Failsafe、Gradle Testタスク分離。無効化・Disabledは理由と復旧条件付き事前承認、条件付きテストは合理的環境理由のみ、不安定テスト隠蔽目的の再試行禁止、最終全対象分類実行。
## 品質
JaCoCoのLine/Branchを含む計測可能な指標は最終100%を目標としpolicies/testing.mdに従う。重要業務・認証認可の正常異常境界権限優先。Lombok生成コード除外は合理的理由を明示し、重要な生成動作は検証。水増し禁止。必要時PIT/ArchUnit、レポート保存、数値のみで判断しない。
