import assert from 'node:assert/strict';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { resolve } from 'node:path';
import test from 'node:test';
import type { IntegrationsRuntimeConfig } from '../src/config/integrations.js';
import {
  createLibraryStorageKey,
  createObjectStorage,
} from '../src/storage/object-storage.js';

test('local library storage round-trips bytes with generated opaque keys', async () => {
  const root = await mkdtemp(resolve(tmpdir(), 'mana-ai-library-'));
  try {
    const storage = createObjectStorage({
      provider: 'local',
      localDirectory: root,
      maxUploadBytes: 1024,
      allowedMimeTypes: [],
    } satisfies IntegrationsRuntimeConfig['storage']);
    const key = createLibraryStorageKey();
    assert.match(key, /^library\/[0-9a-f-]{36}$/u);
    const content = Buffer.from('private library file');
    await storage.put(key, content, 'text/plain');
    assert.deepEqual(await storage.get(key), content);
    await storage.delete(key);
    await assert.rejects(storage.get(key), { code: 'ENOENT' });
  } finally {
    await rm(root, { recursive: true, force: true });
  }
});
