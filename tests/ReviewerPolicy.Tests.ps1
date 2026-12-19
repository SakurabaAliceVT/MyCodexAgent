Describe 'Reviewer read-only policy contract' {
    BeforeAll {
        $script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
        $script:SandboxPolicy = Get-Content -Raw (Join-Path $script:RepoRoot 'policies/sandbox.md')
    }

    It 'explicitly prohibits filesystem mutations, write commands, and delegation' {
        $requiredPolicyTerms = @(
            '対象リポジトリ内外',
            '作成・更新・上書き・削除・移動・リネーム',
            '一時ファイル',
            '作成後に削除して差分を残さない',
            '書込みを行うコマンド',
            '他Agentへの再委譲も禁止',
            '標準出力',
            'パイプライン',
            'メモリ上の処理',
            '確認できなかった内容と理由'
        )

        foreach ($term in $requiredPolicyTerms) {
            $script:SandboxPolicy | Should -Match ([regex]::Escape($term))
        }
    }

    It 'connects every existing read-only agent and review skill to the shared policy' {
        $readOnlyFiles = @(
            'agents/reviewer.toml',
            'agents/securityReviewer.toml',
            'agents/researcher.toml',
            'skills/independent-review/SKILL.md',
            'skills/security-review/SKILL.md',
            'policies/review.md'
        )

        foreach ($relativePath in $readOnlyFiles) {
            $content = Get-Content -Raw (Join-Path $script:RepoRoot $relativePath)
            $content | Should -Match 'policies/sandbox\.md' -Because $relativePath
            $content | Should -Match '読み取り専用' -Because $relativePath
        }
    }
}
