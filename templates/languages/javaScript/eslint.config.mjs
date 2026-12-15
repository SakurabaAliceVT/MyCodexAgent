import js from "@eslint/js";

export default [
    {
        ignores: ["node_modules/**", "dist/**", "coverage/**", "**/generated/**"],
    },
    js.configs.recommended,
    {
        files: ["**/*.{js,mjs,cjs}"],
        rules: {
            curly: ["error", "all"],
            eqeqeq: ["error", "always"],
            "no-var": "error",
            "prefer-const": "error",
        },
    },
];
