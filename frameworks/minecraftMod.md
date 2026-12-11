# Minecraft MOD 開発規程
## MC1 対象環境
Minecraft Java Editionを対象。開始時にMinecraftバージョン、対応環境、MODローダーを確認（既知なら再質問不要）。標準ローダーは定めない。対象Minecraft版で利用可能なNeoForge、Forge、Fabricその他のローダーを公式資料で確認し、必須依存MOD、API、互換性、要件から選定。ユーザー指定優先、複数の有力候補があれば比較・推奨案を提示。複数ローダー対応は指示時のみ。Java版は対象Minecraft/ローダーの要求を優先しJava共通の21固定を適用しない。Minecraft版・ローダー変更は理由付き事前承認。Snapshotは明示指示時のみ。対象版公式文書必須。
## MC2 ビルド
Gradle、Wrapper必須、DSLはローダー公式テンプレートに従う。公式MDK/テンプレート・公式推奨プラグイン・Mappingsを優先。Java Toolchain明示、gradle.properties等で版管理。開発クライアント/サーバーはGradle実行タスク、開発ワールドは本番分離。Minecraft本体をリポジトリに格納しない。生成物はgitignore。
## MC3 クライアント・サーバー
開始時にシングル/マルチ、導入先（クライアントのみ/サーバーのみ/双方）を確認。ゲーム状態・ルール・アイテム付与等は原則論理サーバーが決定。描画、GUI、入力、演出はクライアント。Dedicated Serverからクライアント専用クラスを参照しない。統合サーバーとの差異を考慮。サーバー対応ならDedicated Server検証必須。
## MC4 構成
エントリーポイントは初期化・登録主体。registry/event/network/command/client/server/service/integration/data/storage/config等を責務に応じ分離。必要時item/block/entity/mixin等。不要なパッケージを形式的に作らない。Spring MVC構成を強制しない。
## MC5 API
Minecraft既存機能・ローダー公式API、イベント/Callback、標準Registry、Entity登録、GameRuleを優先。コマンドはBrigadier。Mixin、Access Widener/Transformer等は標準APIで困難な場合のみ。Minecraft本体直接改変原則禁止、CoreMod/直接バイトコード改変は理由付き事前承認、Reflection内部アクセス原則回避、他MOD内部改変は原則事前承認。
## MC6 スレッド・性能
ゲーム状態変更は対応ゲームスレッド上。HTTP・長時間I/Oは非同期化し結果をゲームスレッドへ戻す。Tick処理最小化、毎Tick全Entity/Block走査原則禁止、ゲームスレッドThread.sleep禁止。Tick/適切なスケジューラー、チャンク強制ロード必要時のみ、大量ブロック変更の分割、離脱時参照解放、TPS/MSPT/FPS等評価、終了時スレッド解放。
## MC7 通信
標準パケット機構、必要時プロトコル版管理、MOD名前空間、入力・権限検証必須、サーバー認識の送信元で識別。クライアント申告を無条件に信用しない。サイズ最小化、差分同期検討、頻度/容量制限、版不一致の明確なエラー、外部REST/WebSocketとゲーム内通信分離。
## MC8 データ
ワールド固有データは標準永続化機構、プレイヤーUUID、アイテムは対象版Data Components等、設定はローダー標準優先。独自ファイルは必要時、外部DBは要件次第。スキーマ版管理・移行、ワールド破損対策、保存失敗検出/記録、再起動復元、切断時は個別仕様。MOD削除影響を文書化。既存ワールド破壊的変更は無断禁止、本番ワールド試験事前承認。
## MC9 UI・リソース
標準Screen、Menu/ScreenHandler、HUD拡張、Minecraft描画・音声基盤優先。Direct3D/Vulkan等の直接利用原則禁止、ネイティブゲーム向け描画/音声API採用規程は適用しない。GUIスケール追従、複数解像度、標準リソース構成、キー設定変更可、翻訳キー、日本語・英語標準、標準UIとの整合、必要時リソースパック互換。
## MC10 データ生成
レシピ/Loot Table/Advancement標準形式、Tag積極利用、Data Generation積極利用、モデル等生成検討、手動編集との競合防止、データパック拡張検討、MOD ID名前空間、ID衝突回避、Registry ID変更のセーブ影響確認、Vanilla上書き必要時のみ。
## MC11 互換性
必須依存最小限、任意依存未導入時正常起動、対応版範囲明示、公開API優先、ローダー標準で存在確認、専用クラス分離。外部Javaライブラリ必要時、同梱はローダー推奨、クラスローダー/版衝突考慮、競合検出時報告、指定最適化MOD検証必須、必要時MODパック結合テスト。
## MC12 外部連携
ゲームロジックと分離、わんコメはdomains/oneComme.md準拠。OneSDKを使用する外部コンポーネント経由可。接続先外部設定、REST/WebSocket/IPC等選択。接続失敗で本体を原則停止しない、バックオフ、必要時重複防止・キュー、ゲームスレッドで反映、外部入力検証、認証情報埋込禁止、外部停止影響最小化、企画固有仕様遵守、指定時サプライズ内容秘匿。
## MC13 品質
JUnit Jupiter/Mockito、ゲームロジックの本体依存分離、対応版GameTest積極利用。対応クライアント/Dedicated Server起動、マルチ対応時通信、永続データ保存再読込、再起動復元、切断、外部連携障害、指定MOD互換性を検証。必要時TPS/MSPT計測。実際の配布JARで動作確認、不能なら未検証明記。commit・テスト・独立レビュー・pushは共通規程に従う。
## MC14 配布
MOD用JAR、開始時MOD ID確定、変更事前承認、SemVer、JAR名にMOD名・Minecraft版・MOD版等。ローダー標準メタデータに対象Minecraft/ローダー/依存MOD明示。CHANGELOG必須、README導入方法、公開先はユーザー指示、CurseForge/Modrinth公開事前承認。Minecraft本体再配布禁止、素材ライセンス確認、EULA/Usage Guidelines遵守。
## ローダー固有規程
選択したローダーの個別規程が存在する場合は併読する。対象版でのAPI名・登録・通信・永続化・テスト方式は公式文書を確認し、別ローダーのAPIを混用しない。

MC8のスキーマ版管理はデータ移行許可を意味しない。既存ワールド・セーブデータの移行・一括変換・移行コードはユーザー明示指示なし禁止（policies/database.md）。
