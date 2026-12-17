import { randomUUID } from 'node:crypto';
import express, { Router } from 'express';
import { z } from 'zod';
import type { AppConfig } from '../config.js';
import { requireAuthentication } from '../auth/middleware.js';
import type { TokenVerifier } from '../auth/tokens.js';
import { ChatRepository } from '../chat/repository.js';
import { ApiError } from '../errors.js';
import type { ObjectStorage } from '../storage/object-storage.js';
import { createLibraryStorageKey } from '../storage/object-storage.js';
import type { IntegrationsRuntimeConfig } from '../config/integrations.js';
import { LibraryRepository } from './repository.js';

const FileIdSchema = z.string().uuid();

export function createLibraryRouter(dependencies: {
  config: AppConfig;
  verifier: TokenVerifier;
  chatRepository: ChatRepository;
  libraryRepository: LibraryRepository;
  storage: ObjectStorage;
  storageConfig: IntegrationsRuntimeConfig['storage'];
}): Router {
  const router = Router();
  const authenticate = requireAuthentication(dependencies.verifier);
  const { storageConfig } = dependencies;

  router.get('/library/files', authenticate, async (request, response, next) => {
    try {
      const files = await dependencies.libraryRepository.list(request.auth!.subject);
      response.json({
        files: files.map(({ storage_key: _storageKey, ...file }) => file),
      });
    } catch (error) {
      next(error);
    }
  });

  router.post(
    '/library/files',
    authenticate,
    express.raw({
      type: 'application/octet-stream',
      limit: storageConfig.maxUploadBytes,
      inflate: false,
    }),
    async (request, response, next) => {
      try {
        const subject = request.auth!.subject;
        const mimeType = request.header('x-file-mime-type')?.trim().toLowerCase();
        const fileName = decodeFileName(request.header('x-file-name'));
        if (!mimeType || !storageConfig.allowedMimeTypes.includes(mimeType)) {
          throw new ApiError(415, 'unsupported_file_type', 'This file type is not enabled for the library.');
        }
        if (!Buffer.isBuffer(request.body) || request.body.byteLength === 0) {
          throw new ApiError(400, 'empty_file', 'Choose a non-empty file to upload.');
        }
        if (request.body.byteLength > storageConfig.maxUploadBytes) {
          throw new ApiError(413, 'file_too_large', 'The file exceeds the configured upload limit.');
        }
        await dependencies.chatRepository.consumeChatQuota(
          subject,
          dependencies.config.chatRateLimitPerMinute,
        );

        const id = randomUUID();
        const storageKey = createLibraryStorageKey();
        await dependencies.storage.put(storageKey, request.body, mimeType);
        let file;
        try {
          file = await dependencies.libraryRepository.create({
            id,
            ownerSubject: subject,
            fileName,
            mimeType,
            byteSize: request.body.byteLength,
            storageKey,
          });
        } catch (error) {
          await dependencies.storage.delete(storageKey);
          throw error;
        }
        const { storage_key: _storageKey, ...publicFile } = file;
        response.status(201).json({ file: publicFile });
      } catch (error) {
        next(error);
      }
    },
  );

  router.get('/library/files/:id', authenticate, async (request, response, next) => {
    try {
      const id = FileIdSchema.parse(request.params.id);
      const file = await dependencies.libraryRepository.get(request.auth!.subject, id);
      const bytes = await dependencies.storage.get(file.storage_key);
      response.setHeader('content-type', file.mime_type);
      response.setHeader('content-length', bytes.byteLength);
      response.setHeader('content-disposition', `attachment; filename*=UTF-8''${encodeURIComponent(file.file_name)}`);
      response.setHeader('x-content-type-options', 'nosniff');
      response.send(bytes);
    } catch (error) {
      next(error);
    }
  });

  router.delete('/library/files/:id', authenticate, async (request, response, next) => {
    try {
      const id = FileIdSchema.parse(request.params.id);
      const file = await dependencies.libraryRepository.get(request.auth!.subject, id);
      await dependencies.storage.delete(file.storage_key);
      await dependencies.libraryRepository.delete(request.auth!.subject, id);
      response.status(204).end();
    } catch (error) {
      next(error);
    }
  });

  return router;
}

function decodeFileName(value: string | undefined): string {
  if (!value) {
    throw new ApiError(400, 'invalid_file_name', 'A file name is required.');
  }
  let fileName: string;
  try {
    fileName = decodeURIComponent(value);
  } catch {
    throw new ApiError(400, 'invalid_file_name', 'The file name is invalid.');
  }
  if (
    fileName.trim().length === 0 ||
    fileName.length > 255 ||
    /[\\/\0\r\n]/u.test(fileName) ||
    fileName === '.' ||
    fileName === '..'
  ) {
    throw new ApiError(400, 'invalid_file_name', 'The file name is invalid.');
  }
  return fileName;
}
