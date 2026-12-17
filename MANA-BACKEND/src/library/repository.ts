import type { Pool } from 'pg';
import { ApiError } from '../errors.js';

export interface LibraryFileRecord {
  id: string;
  file_name: string;
  mime_type: string;
  byte_size: number;
  created_at: Date;
  storage_key: string;
}

export class LibraryRepository {
  constructor(private readonly pool: Pool) {}

  async create(input: {
    id: string;
    ownerSubject: string;
    fileName: string;
    mimeType: string;
    byteSize: number;
    storageKey: string;
  }): Promise<LibraryFileRecord> {
    const result = await this.pool.query<LibraryFileRecord>(
      `INSERT INTO ai_library_files
        (id, owner_subject, file_name, mime_type, byte_size, storage_key)
       VALUES ($1, $2, $3, $4, $5, $6)
       RETURNING id, file_name, mime_type, byte_size, created_at, storage_key`,
      [
        input.id,
        input.ownerSubject,
        input.fileName,
        input.mimeType,
        input.byteSize,
        input.storageKey,
      ],
    );
    return result.rows[0]!;
  }

  async list(ownerSubject: string): Promise<LibraryFileRecord[]> {
    const result = await this.pool.query<LibraryFileRecord>(
      `SELECT id, file_name, mime_type, byte_size, created_at, storage_key
       FROM ai_library_files
       WHERE owner_subject = $1
       ORDER BY created_at DESC, id
       LIMIT 100`,
      [ownerSubject],
    );
    return result.rows;
  }

  async get(ownerSubject: string, id: string): Promise<LibraryFileRecord> {
    const result = await this.pool.query<LibraryFileRecord>(
      `SELECT id, file_name, mime_type, byte_size, created_at, storage_key
       FROM ai_library_files
       WHERE owner_subject = $1 AND id = $2`,
      [ownerSubject, id],
    );
    const file = result.rows[0];
    if (!file) {
      throw new ApiError(404, 'library_file_not_found', 'The library file was not found.');
    }
    return file;
  }

  async delete(ownerSubject: string, id: string): Promise<void> {
    const result = await this.pool.query(
      'DELETE FROM ai_library_files WHERE owner_subject = $1 AND id = $2',
      [ownerSubject, id],
    );
    if (result.rowCount === 0) {
      throw new ApiError(404, 'library_file_not_found', 'The library file was not found.');
    }
  }
}
