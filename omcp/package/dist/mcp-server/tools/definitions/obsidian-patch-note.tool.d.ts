/**
 * @fileoverview obsidian_patch_note — surgical edit (`append` / `prepend` /
 * `replace`) of a heading, block reference, or frontmatter field. Uses the
 * upstream Local REST API v3 PATCH protocol.
 * @module mcp-server/tools/definitions/obsidian-patch-note.tool
 */
import { z } from '@cyanheads/mcp-ts-core';
import { JsonRpcErrorCode } from '@cyanheads/mcp-ts-core/errors';
export declare const obsidianPatchNote: import("@cyanheads/mcp-ts-core").ToolDefinition<z.ZodObject<{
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
    section: z.ZodObject<{
        type: z.ZodEnum<{
            block: "block";
            frontmatter: "frontmatter";
            heading: "heading";
        }>;
        target: z.ZodString;
    }, z.core.$strip>;
    operation: z.ZodEnum<{
        append: "append";
        prepend: "prepend";
        replace: "replace";
    }>;
    content: z.ZodString;
    contentType: z.ZodDefault<z.ZodEnum<{
        json: "json";
        markdown: "markdown";
    }>>;
    patchOptions: z.ZodOptional<z.ZodObject<{
        createTargetIfMissing: z.ZodDefault<z.ZodBoolean>;
        applyIfContentPreexists: z.ZodDefault<z.ZodBoolean>;
        trimTargetWhitespace: z.ZodDefault<z.ZodBoolean>;
    }, z.core.$strip>>;
}, z.core.$strip>, z.ZodObject<{
    path: z.ZodString;
    section: z.ZodObject<{
        type: z.ZodEnum<{
            block: "block";
            frontmatter: "frontmatter";
            heading: "heading";
        }>;
        target: z.ZodString;
    }, z.core.$strip>;
    operation: z.ZodEnum<{
        append: "append";
        prepend: "prepend";
        replace: "replace";
    }>;
    previousSizeInBytes: z.ZodNumber;
    currentSizeInBytes: z.ZodNumber;
}, z.core.$strip>, readonly [{
    readonly reason: "path_forbidden";
    readonly code: JsonRpcErrorCode.Forbidden;
    readonly when: "The target path is outside OBSIDIAN_WRITE_PATHS, or OBSIDIAN_READ_ONLY=true denies all writes.";
    readonly recovery: "Use a path inside the configured write scope. The error data echoes the active scope.";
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
    readonly reason: "section_target_missing";
    readonly code: JsonRpcErrorCode.ValidationError;
    readonly when: "The named heading/block/frontmatter field does not exist in the note. Use `obsidian_get_note` with `format: \"document-map\"` to discover available targets.";
    readonly recovery: "Call obsidian_get_note with format document-map to discover the available targets.";
}, {
    readonly reason: "ambiguous_section";
    readonly code: JsonRpcErrorCode.Conflict;
    readonly when: "A bare heading leaf name matches more than one heading in the note, so the write target is undetermined.";
    readonly recovery: "Retry with one of the full Parent::Child heading paths listed in `candidates` on the error data.";
}, {
    readonly reason: "content_preexists";
    readonly code: JsonRpcErrorCode.ValidationError;
    readonly when: "The supplied content already appears at the target — the patch was rejected to keep retries idempotent (the default).";
    readonly recovery: "Pass `patchOptions.applyIfContentPreexists: true` to force-apply over preexisting content, or change the content to something not already present.";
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
//# sourceMappingURL=obsidian-patch-note.tool.d.ts.map