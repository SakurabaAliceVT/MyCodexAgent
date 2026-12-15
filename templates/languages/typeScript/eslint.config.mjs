import js from "@eslint/js";
import { defineConfig } from "eslint/config";
import tseslint from "typescript-eslint";

export default defineConfig(
    {
        ignores: [
            "node_modules/**",
            "dist/**",
            "coverage/**",
            "**/generated/**",
        ],
    },
    {
        files: ["**/*.ts", "**/*.tsx"],
        extends: [
            js.configs.recommended,
            tseslint.configs.recommendedTypeChecked,
        ],
        languageOptions: {
            parserOptions: {
                projectService: true,
                tsconfigRootDir: import.meta.dirname,
            },
        },
        rules: {
            curly: ["error", "all"],
            eqeqeq: ["error", "always"],
            "@typescript-eslint/no-explicit-any": "error",
        },
    },
);
