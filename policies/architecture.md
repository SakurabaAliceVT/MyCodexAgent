# 共通設計
SOLID、DI、外部依存等のインターフェース分離、循環依存原則禁止、明確なコンポーネント境界。設定とコードを分離。例外を握り潰さず伝播、適切なログレベル、機密情報除外、リソース確実解放、障害分離、通信タイムアウト・再試行・障害処理。
サーバーは可能な限りMVCベースの model/repository/service/controller 構成。modelはデータ・ドメイン、repositoryは永続化、serviceは業務処理・トランザクション、controllerは入出力・検証・service呼び出し。controllerからDB/repositoryへの直接アクセス、業務ロジックのcontroller/repositoryへの混入、serviceのHTTP固有依存、循環依存は禁止。viewは必要時のみ。DTO・config・exception・middleware・security・validation・mapper等を適宜追加する。空の層を形式的に作らない。逸脱理由と代替構造を明示。既存構造の無断大改修禁止。
