/**
 * @fileoverview obsidian://tags — vault tag listing with usage counts, for
 * clients that prefer attaching resources.
 *
 * Not a mirror of `obsidian_list_tags`: this is a snapshot of the upstream
 * `/tags/` payload, returned whole and in upstream order. The tool shapes the
 * same payload for an LLM caller — count-descending, capped, filterable — and
 * that shaping deliberately lives in the tool handler rather than the shared
 * `ObsidianService.listTags` both call.
 * @module mcp-server/resources/definitions/obsidian-tags.resource
 */
import { z } from '@cyanheads/mcp-ts-core';
export declare const obsidianTags: import("@cyanheads/mcp-ts-core").ResourceDefinition<z.ZodObject<{}, z.core.$strip>, z.ZodObject<{
    tags: z.ZodArray<z.ZodObject<{
        name: z.ZodString;
        count: z.ZodNumber;
    }, z.core.$strip>>;
}, z.core.$strip>, undefined>;
//# sourceMappingURL=obsidian-tags.resource.d.ts.map