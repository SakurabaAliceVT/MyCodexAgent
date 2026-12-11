# SQL
通常業務処理は選定ORM/データアクセスライブラリを優先。直接SQLはスキーマ管理、ORMで困難な処理、性能調査、DB固有機能、ORM不要の組込等に限定し既存承認規程に従う。SQL予約語大文字、識別子lowerCamelCaseを基本、製品の引用符規則遵守、明示列・JOIN条件、パラメーター化必須、動的識別子はallowlist。SELECT *原則回避、実行計画・索引・ロック・取引境界を考慮。調査は原則read-only、本番操作承認。データ移行は明示指示なし禁止（policies/database.md、authority.md）。
