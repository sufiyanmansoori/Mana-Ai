import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import express from 'express';
import { createServer, type Server } from 'node:http';
import type { AddressInfo } from 'node:net';
import type { AppConfig } from '../src/config.js';
import type { ChatRepository } from '../src/chat/repository.js';
import { ApiError } from '../src/errors.js';
import { createLibraryRouter } from '../src/library/routes.js';
import type { LibraryFileRecord, LibraryRepository } from '../src/library/repository.js';
import type { ObjectStorage } from '../src/storage/object-storage.js';

const config: AppConfig = {
  nodeEnv: 'test',
  host: '127.0.0.1',
  port: 0,
  corsOrigins: [],
  databaseUrl: 'postgres://test:test@localhost/test',
  databaseSsl: 'disable',
  adminSubjects: [],
  aiProvider: 'openai-compatible',
  aiBaseUrl: 'https://api.openai.com/v1',
  aiModel: 'test-model',
  aiAllowedModels: ['test-model'],
  aiTimeoutMs: 1000,
  chatRateLimitPerMinute: 10,
  chatMaxInputMessages: 10,
  chatMaxMessageCharacters: 500,
  chatMaxResponseBytes: 1024,
  logLevel: 'silent',
  integrationsConfig: {
    storage: {
      provider: 'local',
      localDirectory: '.test-uploads',
      maxUploadBytes: 1024,
      allowedMimeTypes: ['application/pdf'],
    },
  },
};

const files = new Map<string, LibraryFileRecord & { owner: string }>();
const objects = new Map<string, Buffer>();
let server: Server;
let baseUrl: string;

before(async () => {
  const libraryRepository = {
    async create(input: {
      id: string;
      ownerSubject: string;
      fileName: string;
      mimeType: string;
      byteSize: number;
      storageKey: string;
    }) {
      const file = {
        id: input.id,
        file_name: input.fileName,
        mime_type: input.mimeType,
        byte_size: input.byteSize,
        created_at: new Date('2026-01-01T00:00:00.000Z'),
        storage_key: input.storageKey,
        owner: input.ownerSubject,
      };
      files.set(file.id, file);
      return file;
    },
    async list(owner: string) {
      return [...files.values()].filter((file) => file.owner === owner);
    },
    async get(owner: string, id: string) {
      const file = files.get(id);
      if (!file || file.owner !== owner) {
        throw new ApiError(404, 'library_file_not_found', 'The library file was not found.');
      }
      return file;
    },
    async delete(owner: string, id: string) {
      const file = files.get(id);
      if (!file || file.owner !== owner) {
        throw new ApiError(404, 'library_file_not_found', 'The library file was not found.');
      }
      files.delete(id);
    },
  } as unknown as LibraryRepository;
  const storage: ObjectStorage = {
    async put(key, value) {
      objects.set(key, Buffer.from(value));
    },
    async get(key) {
      const value = objects.get(key);
      if (!value) throw new ApiError(404, 'library_file_not_found', 'The library file was not found.');
      return value;
    },
    async delete(key) {
      objects.delete(key);
    },
  };
  const app = express();
  app.use('/v1', createLibraryRouter({
    config,
    verifier: async (token) => ({ subject: token === 'owner-token' ? 'owner' : 'other' }),
    chatRepository: {
      consumeChatQuota: async () => {},
    } as unknown as ChatRepository,
    libraryRepository,
    storage,
    storageConfig: config.integrationsConfig!.storage,
  }));
  app.use((error: unknown, _request: unknown, response: {
    status(code: number): { json(body: unknown): void };
  }, _next: unknown) => {
    const status = error instanceof ApiError ? error.status : 500;
    response.status(status).json({ message: error instanceof Error ? error.message : 'Error.' });
  });
  server = createServer(app);
  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
  baseUrl = `http://127.0.0.1:${(server.address() as AddressInfo).port}/v1/library/files`;
});

after(async () => {
  await new Promise<void>((resolve, reject) => {
    server.close((error) => error ? reject(error) : resolve());
  });
});

test('library uploads are authenticated and file bytes are owner-scoped', async () => {
  const content = Buffer.from('%PDF');
  const upload = await fetch(baseUrl, {
    method: 'POST',
    headers: {
      authorization: 'Bearer owner-token',
      'content-type': 'application/octet-stream',
      'x-file-name': encodeURIComponent('notes.pdf'),
      'x-file-mime-type': 'application/pdf',
    },
    body: content,
  });
  assert.equal(upload.status, 201);
  const result = await upload.json() as { file: { id: string; file_name: string } };
  assert.equal(result.file.file_name, 'notes.pdf');

  const unauthorized = await fetch(baseUrl);
  assert.equal(unauthorized.status, 401);

  const forbidden = await fetch(`${baseUrl}/${result.file.id}`, {
    headers: { authorization: 'Bearer another-user-token' },
  });
  assert.equal(forbidden.status, 404);

  const download = await fetch(`${baseUrl}/${result.file.id}`, {
    headers: { authorization: 'Bearer owner-token' },
  });
  assert.equal(download.status, 200);
  assert.deepEqual(Buffer.from(await download.arrayBuffer()), content);
});
