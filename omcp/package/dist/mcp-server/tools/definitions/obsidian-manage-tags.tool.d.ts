/**
 * @fileoverview obsidian_manage_tags — add/remove/list tags across both
 * frontmatter (`tags:` array) and inline (`#tag`) syntax. The service layer
 * reconciles both representations; inline matches inside fenced code blocks
 * are left alone.
 * @module mcp-server/tools/definitions/obsidian-manage-tags.tool
 */
import { z } from '@cyanheads/mcp-ts-core';
import { JsonRpcErrorCode } from '@cyanheads/mcp-ts-core/errors';
export declare const obsidianManageTags: import("@cyanheads/mcp-ts-core").ToolDefinition<z.ZodObject<{
    target: z.ZodDiscriminatedUnion<[z.ZodObject<{
        type: z.ZodLiteral<"path">;
        path: z.ZodString;
    }, z.core.$strip>, z.ZodObject<{
        type: z.ZodLiteral<"active">;
    }, z.core.$strip>, z.ZodObject<{
        type: z.ZodLiteral<"periodic">;
        period: z.ZodEnum<{
            daily: "daily";
            monthly: "monthly";
            quarterly: "quarterly";
            weekly: "weekly";
            yearly: "yearly";
        }>;
        date: z.ZodOptional<z.ZodString>;
    }, z.core.$strip>], "type">;
    operation: z.ZodEnum<{
        add: "add";
        list: "list";
        remove: "remove";
    }>;
    tags: z.ZodOptional<z.ZodArray<z.ZodString>>;
    location: z.ZodDefault<z.ZodEnum<{
        both: "both";
        frontmatter: "frontmatter";
        inline: "inline";
    }>>;
}, z.core.$strip>, z.ZodObject<{
    result: z.ZodDiscriminatedUnion<[z.ZodObject<{
        operation: z.ZodLiteral<"list">;
        path: z.ZodString;
        tags: z.ZodObject<{
            frontmatter: z.ZodArray<z.ZodString>;
            inline: z.ZodArray<z.ZodString>;
            all: z.ZodArray<z.ZodString>;
        }, z.core.$strip>;
    }, z.core.$strip>, z.ZodObject<{
        operation: z.ZodLiteral<"add">;
        path: z.ZodString;
        applied: z.ZodArray<z.ZodString>;
        skipped: z.ZodArray<z.ZodString>;
        tags: z.ZodArray<z.ZodString>;
        previousSizeInBytes: z.ZodNumber;
        currentSizeInBytes: z.ZodNumber;
    }, z.core.$strip>, z.ZodObject<{
        operation: z.ZodLiteral<"remove">;
        path: z.ZodString;
        applied: z.ZodArray<z.ZodString>;
        skipped: z.ZodArray<z.ZodString>;
        tags: z.ZodArray<z.ZodString>;
        previousSizeInBytes: z.ZodNumber;
        currentSizeInBytes: z.ZodNumber;
    }, z.core.$strip>], "operation">;
}, z.core.$strip>, readonly [{
    readonly reason: "path_forbidden";
    readonly code: JsonRpcErrorCode.Forbidden;
    readonly when: "`list` requires the path to be readable; `add`/`remove` require it to be inside OBSIDIAN_WRITE_PATHS, with OBSIDIAN_READ_ONLY=false.";
    readonly recovery: "Use a path inside the configured scope. The error data echoes the active scope.";
}, {
    readonly reason: "tags_required";
    readonly code: JsonRpcErrorCode.ValidationError;
    readonly when: "`operation` is \"add\" or \"remove\" but `tags` was empty or omitted.";
    readonly recovery: "Pass a non-empty `tags` array (without `#`), e.g. `[\"draft\", \"wip\"]`.";
}, {
    readonly reason: "note_missing";
    readonly code: JsonRpcErrorCode.NotFound;
    readonly when: "The vault path does not resolve to an existing note.";
    readonly recovery: "Verify the path with obsidian_list_notes or use obsidian_search_notes to locate the note.";
}, {
    readonly reason: "no_active_file";
    readonly code: JsonRpcErrorCode.NotFound;
    readonly when: "Target was `active` but no file is currently open in Obsidian.";
    readonly recovery: "Call obsidian_open_in_ui to focus a file, or pass an explicit path target instead.";
}, {
    readonly reason: "periodic_not_found";
    readonly code: JsonRpcErrorCode.NotFound;
    readonly when: "Target was `periodic` but no matching periodic note exists.";
    readonly recovery: "Create the periodic note first or pass an explicit path target.";
}, {
    readonly reason: "periodic_disabled";
    readonly code: JsonRpcErrorCode.ValidationError;
    readonly when: "Target was `periodic` but the requested period is not enabled in Obsidian's Periodic Notes plugin settings.";
    readonly recovery: "Pass an explicit path target — the requested period is disabled in the operator's Periodic Notes plugin.";
}, {
    readonly reason: "path_is_directory";
    readonly code: JsonRpcErrorCode.ValidationError;
    readonly when: "The supplied path names a folder rather than a note file.";
    readonly recovery: "Call obsidian_list_notes with this path to list the folder, then retry with the full path of one of the files it returns.";
}, {
    readonly reason: "path_traversal";
    readonly code: JsonRpcErrorCode.ValidationError;
    readonly when: "The path contains a `.` or `..` segment, which is rejected to prevent vault escape.";
    readonly recovery: "Supply a vault-relative path with no `.` or `..` segments, e.g. \"Projects/Note.md\". Use obsidian_list_notes to browse the vault.";
}], undefined>;
//# sourceMappingURL=obsidian-manage-tags.tool.d.ts.map