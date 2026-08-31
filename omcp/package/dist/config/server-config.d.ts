/**
 * @fileoverview Server-specific config for obsidian-mcp-server.
 * Loads OBSIDIAN_* env vars used by the Obsidian Local REST API service layer.
 * @module config/server-config
 */
import { z } from '@cyanheads/mcp-ts-core';
declare const ServerConfigSchema: z.ZodObject<{
    apiKey: z.ZodString;
    baseUrl: z.ZodPreprocess<z.ZodDefault<z.ZodString>>;
    verifySsl: z.ZodDefault<z.ZodUnion<readonly [z.ZodBoolean, z.ZodCodec<z.ZodString, z.ZodBoolean>]>>;
    requestTimeoutMs: z.ZodDefault<z.ZodCoercedNumber<unknown>>;
    enableCommands: z.ZodDefault<z.ZodUnion<readonly [z.ZodBoolean, z.ZodCodec<z.ZodString, z.ZodBoolean>]>>;
    readPaths: z.ZodPreprocess<z.ZodPipe<z.ZodOptional<z.ZodArray<z.ZodString>>, z.ZodTransform<string[] | undefined, string[] | undefined>>>;
    writePaths: z.ZodPreprocess<z.ZodPipe<z.ZodOptional<z.ZodArray<z.ZodString>>, z.ZodTransform<string[] | undefined, string[] | undefined>>>;
    readOnly: z.ZodDefault<z.ZodUnion<readonly [z.ZodBoolean, z.ZodCodec<z.ZodString, z.ZodBoolean>]>>;
    omnisearchUrl: z.ZodPreprocess<z.ZodOptional<z.ZodString>>;
}, z.core.$strip>;
export type ServerConfig = z.infer<typeof ServerConfigSchema>;
export declare function getServerConfig(): ServerConfig;
/** Test hook to reset the cached config. Not used at runtime. */
export declare function resetServerConfig(): void;
export {};
//# sourceMappingURL=server-config.d.ts.map