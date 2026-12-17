import type { IntegrationsRuntimeConfig } from '../config/integrations.js';
export interface ObjectStorage {
    put(key: string, bytes: Buffer, mimeType: string): Promise<void>;
    get(key: string): Promise<Buffer>;
    delete(key: string): Promise<void>;
}
export declare function createObjectStorage(config: IntegrationsRuntimeConfig['storage']): ObjectStorage;
export declare function createLibraryStorageKey(): string;
