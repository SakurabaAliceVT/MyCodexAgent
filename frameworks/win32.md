# Win32 API（WN1）
Unicode/W系API、対応OSに応じ安定SDK、GetLastError/HRESULT等を適切に処理。HANDLE RAII、COM WRL ComPtr（Cは明示解放）。Window Class責務別、Window Procedureに業務処理を直接実装しない、メッセージループ専用管理、UIスレッドの長時間処理・ブロッキング禁止。Per-Monitor V2、必要時複数モニター、マニフェスト原則使用、管理者権限・レジストリ必要時のみ、設定保存領域選択、Known Folder API。IPCはNamed Pipe/共有メモリ等、サービスはSCM仕様・専用最小権限アカウント。プロセス起動引数検証、安全なDLL検索、必要時Overlapped I/O、高負荷時IOCP検討、SEH必要時のみ、必要時クラッシュダンプ、非公開API原則禁止。
