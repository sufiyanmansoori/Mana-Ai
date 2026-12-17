import { ApiError } from '../errors.js';
export class LibraryRepository {
    pool;
    constructor(pool) {
        this.pool = pool;
    }
    async create(input) {
        const result = await this.pool.query(`INSERT INTO ai_library_files
        (id, owner_subject, file_name, mime_type, byte_size, storage_key)
       VALUES ($1, $2, $3, $4, $5, $6)
       RETURNING id, file_name, mime_type, byte_size, created_at, storage_key`, [
            input.id,
            input.ownerSubject,
            input.fileName,
            input.mimeType,
            input.byteSize,
            input.storageKey,
        ]);
        return result.rows[0];
    }
    async list(ownerSubject) {
        const result = await this.pool.query(`SELECT id, file_name, mime_type, byte_size, created_at, storage_key
       FROM ai_library_files
       WHERE owner_subject = $1
       ORDER BY created_at DESC, id
       LIMIT 100`, [ownerSubject]);
        return result.rows;
    }
    async get(ownerSubject, id) {
        const result = await this.pool.query(`SELECT id, file_name, mime_type, byte_size, created_at, storage_key
       FROM ai_library_files
       WHERE owner_subject = $1 AND id = $2`, [ownerSubject, id]);
        const file = result.rows[0];
        if (!file) {
            throw new ApiError(404, 'library_file_not_found', 'The library file was not found.');
        }
        return file;
    }
    async delete(ownerSubject, id) {
        const result = await this.pool.query('DELETE FROM ai_library_files WHERE owner_subject = $1 AND id = $2', [ownerSubject, id]);
        if (result.rowCount === 0) {
            throw new ApiError(404, 'library_file_not_found', 'The library file was not found.');
        }
    }
}
//# sourceMappingURL=repository.js.map