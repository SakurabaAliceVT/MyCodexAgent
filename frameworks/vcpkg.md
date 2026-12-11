# vcpkg（VP1）
Windows既存配置 E:\lib\vcpkg、その他はVCPKG_ROOT等。共有設定に絶対パスを埋め込まない。Manifest Mode、vcpkg.json、baseline固定、override必要時のみ。x64-windows/x64-linux/x64-osxを基本。静的リンクは配布・ライセンス要件で決定、Custom Triplet/Overlay Ports必要時のみ。本体・baseline更新は理由付き事前承認。不要Feature無効、必要時Binary Cache、vcpkg_installedはGit対象外。ToolchainはPresets等から指定、ABI/CRT整合性保証。
