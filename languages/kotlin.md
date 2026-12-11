# Kotlin 開発規程
languages/java.mdのうちJVM・依存・設計・命名・品質・配布・性能・セキュリティ等の適用可能な規程を継承する。Kotlin固有事項は本規程を優先し、Java固有構文やLombokをKotlinへ機械的に適用しない。
## 環境・ビルド
Kotlin/JVM標準、対象互換最新安定版、JDKはJava規程（Spring Bootなし21基本、使用時対応最新Java LTS）。既存版維持・変更承認、実験/preview原則禁止。Maven優先、必要時Gradle Kotlin DSL、Wrapper、Maven Central、BOM、依存版管理。Android/Minecraft等基盤標準優先。Kotlin Multiplatform/Native/JS/Wasmは要件時のみ。Java混在可、無指示既存Java→Kotlin変換禁止。AI開発Pythonのみ、KotlinはPython製AIサービス連携のみ。
## 命名・形式
Java共通命名、型UpperCamelCase、関数/変数/property/定数/enum member lowerCamelCase、I prefix不要、主要型とfile名一致、その他責務名、.kt/.kts、4spaces/CRLF/UTF-8 BOMなし/K&R/120目安、日本語KDoc、semicolon不要、wildcard import原則禁止、既存ユーザーindent維持、外部/必須命名例外。
## 言語機能
val優先、var必要時、型推論明確時、公開API戻り型明示、null safety、nullable必要時、!!原則禁止、safe call/Elvis、lateinit初期化保証時、lazy合理時、data class DTO/値object積極、sealed型、value class型安全、object/companion必要時、extension function/property合理時、delegation、scope function適切・多重nest回避、when網羅性、operator overload自然な意味のみ、generics/variance、inline/reified合理時、reflection必要時、read-only collection優先・可変必要時、val/read-onlyと真の不変性を区別しdefensive copy必要時、sequence遅延評価合理時。KotlinコードLombok原則不要、Java側既存規程維持。
## JVM・例外
最小公開範囲、private/internal適切、composition、override、final基本/open必要時、primary constructor DI、top-level関数責務明確、不要global可変禁止。Java platform type境界でnull検証、OptionalはJava相互運用必要時、通常nullable、構造比較==/参照比較===、金額BigDecimal、java.time、NIO、標準暗号/HttpClient等Java規程。checked例外強制なしでも適切処理、原因保持、use/try-finally、runCatchingでcancel等握り潰し禁止、ログ共通、外部入力検証、JVM serialization非信頼禁止、TLS/XXE/ProcessBuilder等Java規程。main初期化限定、graceful shutdown。
## 関連規程
kotlinBuild/kotlinCoroutines/kotlinSerialization/kotlinSpring/kotlinTesting/detekt/ktlint等併読。Spring Boot SB1〜16継承、JPA原則、Flyway、DBサービス適合性優先・MariaDB次点PostgreSQL、データ移行code作成実行明示指示なし禁止、本番変更承認。JUnit Jupiter/Mockito優先、JaCoCo等計測可能指標100%目標。JAR等Java配布規程。Minecraft MOD時既存loader規程とKotlin対応確認。
