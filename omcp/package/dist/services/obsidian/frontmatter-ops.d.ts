/**
 * @fileoverview Read-modify-write helpers for the YAML frontmatter block of a
 * note's raw content. Used by the composed manage-frontmatter / manage-tags
 * tools when the upstream Local REST API has no single-call equivalent.
 * @module services/obsidian/frontmatter-ops
 */
/** The two halves of a note: its raw frontmatter prefix and everything after it. */
export interface Splice {
    /** Everything after the closing fence. The whole file when `hasFrontmatter` is false. */
    body: string;
    /** Closing fence with the newlines around it. Empty when `hasFrontmatter` is false. */
    close: string;
    hasFrontmatter: boolean;
    /** Opening fence and its newline. Empty when `hasFrontmatter` is false. */
    open: string;
    /** The frontmatter prefix verbatim — `open + yamlText + close`, and `''` when there is none. */
    raw: string;
    /** YAML text between the `---` fences. Empty when `hasFrontmatter` is false. */
    yamlText: string;
}
/**
 * Split a note into its raw frontmatter prefix and its body. `raw + body`
 * reconstructs the input byte for byte, which is what makes this the primitive
 * for body-scoped mutations: rebuild with the original `raw` and the frontmatter
 * block is untouched by construction. Rebuilding through `serializeFrontmatter`
 * would instead re-emit the YAML and can reformat scalars nobody asked to change.
 *
 * A file whose fence is never closed, whose `---` sits below the first line, or
 * whose opening `---` carries trailing whitespace has no frontmatter — the whole
 * thing is body, which is also how Obsidian reads each of those shapes.
 */
export declare function splice(content: string): Splice;
/**
 * Describe why `yamlText` is not usable as a frontmatter block, or `undefined`
 * when it is. Catches YAML that no longer parses and YAML that parses to
 * something other than a mapping — the two states in which Obsidian reads no
 * properties at all.
 *
 * It cannot catch an edit that stays well-formed while meaning something else:
 * a renamed key, a scalar that re-parses as a different type. Those are valid
 * YAML and pass this check.
 */
export declare function frontmatterParseError(yamlText: string): string | undefined;
/**
 * Returns the full file content with `key` removed from the frontmatter.
 * If the file has no frontmatter or the key isn't present, returns content
 * unchanged.
 */
export declare function deleteFrontmatterKey(content: string, key: string): string;
export interface TagReconcileResult {
    /** Tags actually changed (added/removed) at one or more locations. */
    applied: string[];
    /** Updated content with the requested tag mutations applied. */
    content: string;
    /** Tags that were already in the desired state at the targeted location(s). */
    skipped: string[];
}
export type TagOperation = 'add' | 'remove';
export type TagLocation = 'frontmatter' | 'inline' | 'both';
/**
 * Add or remove tags across frontmatter (`tags:` array) and inline `#tag`
 * syntax. Inline occurrences inside fenced code blocks are left alone — they
 * are code, not tags.
 */
export declare function reconcileTags(content: string, tags: string[], operation: TagOperation, location: TagLocation): TagReconcileResult;
/**
 * Read-only helpers for `obsidian_manage_tags list`. Inline tags are read from
 * the body only, matching where a removal can actually reach — a `#` inside a
 * YAML scalar is frontmatter, not a tag.
 */
export declare function listTagsFromContent(content: string, frontmatter: Record<string, unknown>): {
    frontmatter: string[];
    inline: string[];
};
//# sourceMappingURL=frontmatter-ops.d.ts.map