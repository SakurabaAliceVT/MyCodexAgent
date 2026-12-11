# Prisma（PR1・PR2）
標準ORM、対応安定版、Prisma Schema、Repository集約、Clientライフサイクル管理・リクエスト毎生成原則禁止、接続情報外部化。IDはBigInt/UUID等要件、モデルUpperCamelCase/field lowerCamelCase、DB共通命名、map/@@map、select必要項目、include適切、N+1回避。transaction Service境界（同一transaction clientをRepositoryへ伝播）、raw SQL困難時のみ、Unsafe原則禁止、parameter化、offset/cursor、batch、DTO変換、DB制約。
Migrate履歴Git、devは開発、deploy本番、production migrate dev禁止/db push原則禁止、resetデータ消失事前承認、resolve事前承認、適用済み変更原則禁止、新規migration、生成SQL確認、seed必要時、テストデータ分離、本番承認・backup・復旧計画、Client生成再現可能、既存DB introspection必要時。

スキーマ管理とデータ移行を区別し、明示指示なしの移行コード作成・実行・backfill等は禁止。policies/database.md適用。
