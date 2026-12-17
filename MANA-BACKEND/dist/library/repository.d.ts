import type { Pool } from 'pg';
export interface LibraryFileRecord {
    id: string;
    file_name: string;
    mime_type: string;
    byte_size: number;
    created_at: Date;
    storage_key: string;
}
export declare class LibraryRepository {
    private readonly pool;
    constructor(pool: Pool);
    create(input: {
        id: string;
        ownerSubject: string;
        fileName: string;
        mimeType: string;
        byteSize: number;
        storageKey: string;
    }): Promise<LibraryFileRecord>;
    list(ownerSubject: string): Promise<LibraryFileRecord[]>;
    get(ownerSubject: string, id: string): Promise<LibraryFileRecord>;
    delete(ownerSubject: string, id: string): Promise<void>;
}
