import { randomUUID } from 'node:crypto';
import { mkdir, readFile, unlink, writeFile } from 'node:fs/promises';
import { dirname, resolve } from 'node:path';
import {
  DeleteObjectCommand,
  GetObjectCommand,
  PutObjectCommand,
  S3Client,
} from '@aws-sdk/client-s3';
import type { IntegrationsRuntimeConfig } from '../config/integrations.js';
import { ApiError } from '../errors.js';

export interface ObjectStorage {
  put(key: string, bytes: Buffer, mimeType: string): Promise<void>;
  get(key: string): Promise<Buffer>;
  delete(key: string): Promise<void>;
}

export function createObjectStorage(
  config: IntegrationsRuntimeConfig['storage'],
): ObjectStorage {
  if (config.provider === 'local') {
    return new LocalObjectStorage(resolve(config.localDirectory));
  }
  if (config.provider === 's3') {
    if (!config.bucket) {
      throw new Error('STORAGE_BUCKET is required when STORAGE_PROVIDER is s3.');
    }
    return new S3ObjectStorage(config);
  }
  throw new Error(`The configured ${config.provider} object storage provider is not implemented.`);
}

export function createLibraryStorageKey(): string {
  return `library/${randomUUID()}`;
}

class LocalObjectStorage implements ObjectStorage {
  constructor(private readonly rootDirectory: string) {}

  async put(key: string, bytes: Buffer): Promise<void> {
    const path = resolve(this.rootDirectory, key);
    if (!path.startsWith(`${this.rootDirectory}\\`) && !path.startsWith(`${this.rootDirectory}/`)) {
      throw new ApiError(400, 'invalid_storage_key', 'The storage key is invalid.');
    }
    await mkdir(dirname(path), { recursive: true, mode: 0o700 });
    await writeFile(path, bytes, { flag: 'wx', mode: 0o600 });
  }

  async get(key: string): Promise<Buffer> {
    return readFile(resolve(this.rootDirectory, key));
  }

  async delete(key: string): Promise<void> {
    try {
      await unlink(resolve(this.rootDirectory, key));
    } catch (error) {
      if (isNodeError(error) && error.code === 'ENOENT') return;
      throw error;
    }
  }
}

class S3ObjectStorage implements ObjectStorage {
  private readonly client: S3Client;

  constructor(private readonly config: IntegrationsRuntimeConfig['storage']) {
    this.client = new S3Client({
      region: config.region ?? 'us-east-1',
      ...(config.endpoint
        ? { endpoint: config.endpoint, forcePathStyle: true }
        : {}),
      ...(config.accessKeyId && config.secretAccessKey
        ? {
            credentials: {
              accessKeyId: config.accessKeyId,
              secretAccessKey: config.secretAccessKey,
            },
          }
        : {}),
    });
  }

  async put(key: string, bytes: Buffer, mimeType: string): Promise<void> {
    await this.client.send(new PutObjectCommand({
      Bucket: this.config.bucket,
      Key: key,
      Body: bytes,
      ContentLength: bytes.byteLength,
      ContentType: mimeType,
    }));
  }

  async get(key: string): Promise<Buffer> {
    const response = await this.client.send(new GetObjectCommand({
      Bucket: this.config.bucket,
      Key: key,
    }));
    if (!response.Body) {
      throw new ApiError(404, 'library_file_not_found', 'The library file was not found.');
    }
    return Buffer.from(await response.Body.transformToByteArray());
  }

  async delete(key: string): Promise<void> {
    await this.client.send(new DeleteObjectCommand({
      Bucket: this.config.bucket,
      Key: key,
    }));
  }
}

function isNodeError(error: unknown): error is NodeJS.ErrnoException {
  return error instanceof Error && 'code' in error;
}
