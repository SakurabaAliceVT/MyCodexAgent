# Kotlinビルド
Maven優先 kotlin-maven-plugin、必要時Gradle Kotlin plugin/Kotlin DSL、Wrapper、標準src/main/kotlin・src/test/kotlinとresources、Java混在時compile順序とsource set確認。JDK toolchain/jvmTarget/Java target/API release整合、Kotlin compiler/stdlib/plugin版整合、languageVersion/apiVersion必要時、warnings原則解消、実験opt-in理由・承認、無断toolchain取得禁止。KSP対応基盤で必要時、kapt既存/Java annotation processor必要時、生成コード直接編集禁止、依存版管理、再現build、実JAR検証。
