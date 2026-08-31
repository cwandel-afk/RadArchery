/**
 * @fileoverview obsidian_list_tags — the most-used tags in the vault, with usage counts.
 * Wraps the plugin's `/tags/` endpoint, then shapes it for an LLM caller: `nameRegex`
 * and `minCount` narrow the candidate set, the survivors are ordered by usage, and
 * `limit` keeps the exploratory zero-argument call bounded on a vault with a long
 * single-use tail. The `obsidian://tags` resource wraps the same endpoint but keeps
 * snapshot semantics — unsorted, uncapped — so the two surfaces differ by design.
 * @module mcp-server/tools/definitions/obsidian-list-tags.tool
 */
import { z } from '@cyanheads/mcp-ts-core';
import { JsonRpcErrorCode } from '@cyanheads/mcp-ts-core/errors';
export declare const obsidianListTags: import("@cyanheads/mcp-ts-core").ToolDefinition<z.ZodObject<{
    nameRegex: z.ZodOptional<z.ZodString>;
    minCount: z.ZodOptional<z.ZodNumber>;
    limit: z.ZodDefault<z.ZodNumber>;
}, z.core.$strip>, z.ZodObject<{
    tags: z.ZodArray<z.ZodObject<{
        name: z.ZodString;
        count: z.ZodNumber;
    }, z.core.$strip>>;
    appliedFilters: z.ZodObject<{
        nameRegex: z.ZodOptional<z.ZodString>;
        minCount: z.ZodOptional<z.ZodNumber>;
        limit: z.ZodNumber;
    }, z.core.$strip>;
}, z.core.$strip>, readonly [{
    readonly reason: "regex_invalid";
    readonly code: JsonRpcErrorCode.ValidationError;
    readonly when: "The supplied `nameRegex` is not a valid ECMAScript regex.";
    readonly recovery: "Use a valid ECMAScript regex (e.g. `^mcp/.*`), or omit nameRegex to disable filtering.";
}, {
    readonly reason: "regex_unsafe";
    readonly code: JsonRpcErrorCode.ValidationError;
    readonly when: "The supplied `nameRegex` is well-formed but exceeds the 256-character limit or contains nested quantifiers known to cause catastrophic backtracking.";
    readonly recovery: "Avoid nested quantifiers like `(a+)+` or `(.*)*`. Use a simpler pattern (e.g. `^mcp/.*`), or omit nameRegex to disable filtering.";
}], {
    readonly notice: z.ZodOptional<z.ZodString>;
    readonly truncated: z.ZodOptional<z.ZodBoolean>;
    readonly shown: z.ZodOptional<z.ZodNumber>;
    readonly cap: z.ZodOptional<z.ZodNumber>;
}>;
//# sourceMappingURL=obsidian-list-tags.tool.d.ts.map