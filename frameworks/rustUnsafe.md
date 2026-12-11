# unsafe（RU1）
原則不使用、Safe Rust困難時のみ、理由明示、範囲最小、Safety Comment必須、unsafe fn/trait/impl契約根拠文書化、raw pointer必要時、transmute回避、MaybeUninit初期化保証、unchecked性能必要性・安全証明、借用制約回避禁止、手動Send/Sync安全保証、UnsafeCell低レベル必要時、safe wrapper隔離、Miri/Sanitizer対応時積極、独立review安全重点、unsafe_op_in_unsafe_fn deny推奨。新規unsafe禁止を基本候補、必要module限定。
