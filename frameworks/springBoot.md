# Spring Boot（確定済み部分）
リレーショナルDBへの操作は原則Spring Data JPA、Hibernate ORM、jakarta.persistence、JpaRepository。modelにエンティティ、repositoryに永続化、serviceに業務処理・原則Transactional境界、controllerに入出力。単純検索はDerived Query Methods、複雑検索はJPQL/Criteria API/Specification。ネイティブSQLはJPAで困難な場合のみ。N+1・不要取得・遅延読み込みに注意。APIは原則DTOに変換。スキーマ変更Flyway、本番Hibernate自動作成・変更禁止。
JDBC/JdbcTemplate/MyBatis/jOOQ等による代替は必要性・JPAで困難な理由を添えた事前承認。非リレーショナルDBは対象外。DB製品・版は個別要件。
Spring BootとJavaの標準バージョンは未確定。新規選定時はユーザー確認を行い、既存プロジェクトの版は維持する。その他の詳細は策定中。
