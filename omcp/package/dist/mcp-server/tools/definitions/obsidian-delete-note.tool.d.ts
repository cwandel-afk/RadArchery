/**
 * @fileoverview obsidian_delete_note — permanently delete a note. Suspends via
 * `ctx.requestInput` to confirm with the user before the DELETE, and is
 * re-entered with the answer on `ctx.inputs`.
 * @module mcp-server/tools/definitions/obsidian-delete-note.tool
 */
import { z } from '@cyanheads/mcp-ts-core';
import { JsonRpcErrorCode } from '@cyanheads/mcp-ts-core/errors';
export declare const obsidianDeleteNote: import("@cyanheads/mcp-ts-core").ToolDefinition<z.ZodObject<{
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
}, z.core.$strip>, z.ZodObject<{
    path: z.ZodString;
    deleted: z.ZodBoolean;
    previousSizeInBytes: z.ZodNumber;
    currentSizeInBytes: z.ZodNumber;
}, z.core.$strip>, readonly [{
    readonly reason: "path_forbidden";
    readonly code: JsonRpcErrorCode.Forbidden;
    readonly when: "The target path is outside OBSIDIAN_WRITE_PATHS, or OBSIDIAN_READ_ONLY=true denies all writes.";
    readonly recovery: "Use a path inside the configured write scope. The error data echoes the active scope.";
}, {
    readonly reason: "cancelled";
    readonly code: JsonRpcErrorCode.InvalidRequest;
    readonly when: "User declined, cancelled, or answered false to the confirmation request.";
    readonly recovery: "Re-run the tool when the user is ready to confirm deletion.";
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
    readonly recovery: "Pass an explicit path target — periodic notes must already exist.";
}, {
    readonly reason: "periodic_disabled";
    readonly code: JsonRpcErrorCode.ValidationError;
    readonly when: "Target was `periodic` but the requested period is not enabled in Obsidian's Periodic Notes plugin settings.";
    readonly recovery: "Pass an explicit path target — the requested period is disabled in the operator's Periodic Notes plugin.";
}, {
    readonly reason: "path_is_directory";
    readonly code: JsonRpcErrorCode.ValidationError;
    readonly when: "The supplied path names a folder rather than a note file. Deleting a folder is not offered — the upstream removes it and everything inside it in one unrecoverable step.";
    readonly recovery: "Call obsidian_list_notes with this path to list the folder, then delete files one at a time by their full paths.";
}, {
    readonly reason: "path_traversal";
    readonly code: JsonRpcErrorCode.ValidationError;
    readonly when: "The path contains a `.` or `..` segment, which is rejected to prevent vault escape.";
    readonly recovery: "Supply a vault-relative path with no `.` or `..` segments, e.g. \"Projects/Note.md\". Use obsidian_list_notes to browse the vault.";
}], undefined>;
//# sourceMappingURL=obsidian-delete-note.tool.d.ts.map