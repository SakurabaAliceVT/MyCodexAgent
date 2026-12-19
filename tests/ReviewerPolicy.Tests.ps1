Describe 'Reviewer read-only policy contract' {
    BeforeAll {
        $script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
        $script:SandboxPolicy = Get-Content -Raw (Join-Path $script:RepoRoot 'policies/sandbox.md')
    }

    It 'explicitly prohibits filesystem mutations, write commands, and delegation' {
        $requiredPolicyPatterns = @(
            '\u5bfe\u8c61\u30ea\u30dd\u30b8\u30c8\u30ea\u5185\u5916',
            '\u4f5c\u6210\u30fb\u66f4\u65b0\u30fb\u4e0a\u66f8\u304d\u30fb\u524a\u9664\u30fb\u79fb\u52d5\u30fb\u30ea\u30cd\u30fc\u30e0',
            '\u4e00\u6642\u30d5\u30a1\u30a4\u30eb',
            '\u4f5c\u6210\u5f8c\u306b\u524a\u9664\u3057\u3066\u5dee\u5206\u3092\u6b8b\u3055\u306a\u3044',
            '\u66f8\u8fbc\u307f\u3092\u884c\u3046\u30b3\u30de\u30f3\u30c9',
            '\u4ed6Agent\u3078\u306e\u518d\u59d4\u8b72\u3082\u7981\u6b62',
            '\u6a19\u6e96\u51fa\u529b',
            '\u30d1\u30a4\u30d7\u30e9\u30a4\u30f3',
            '\u30e1\u30e2\u30ea\u4e0a\u306e\u51e6\u7406',
            '\u78ba\u8a8d\u3067\u304d\u306a\u304b\u3063\u305f\u5185\u5bb9\u3068\u7406\u7531'
        )

        foreach ($pattern in $requiredPolicyPatterns) {
            $script:SandboxPolicy | Should -Match $pattern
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
            $content | Should -Match '\u8aad\u307f\u53d6\u308a\u5c02\u7528' -Because $relativePath
        }
    }
}
