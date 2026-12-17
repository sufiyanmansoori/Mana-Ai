import assert from 'node:assert/strict';
import test from 'node:test';
import {
  createIntegrationsRuntimeConfig,
} from '../src/config/integrations.js';
import { parseEnvironment } from '../src/config/env-schema.js';

function parsedEnvironment(overrides: NodeJS.ProcessEnv = {}) {
  return parseEnvironment({
    DATABASE_URL: 'postgres://mana:test@localhost/mana',
    ...overrides,
  });
}

test('audio transcription reuses credentials only for the official OpenAI endpoint', () => {
  const officialOpenAi = createIntegrationsRuntimeConfig(parsedEnvironment({
    AI_PROVIDER: 'openai',
    AI_API_KEY: 'test-openai-key',
  }));
  assert.equal(officialOpenAi.audioTranscription?.apiKey, 'test-openai-key');

  const compatibleProvider = createIntegrationsRuntimeConfig(parsedEnvironment({
    AI_PROVIDER: 'openai-compatible',
    AI_API_KEY: 'provider-specific-key',
    AI_BASE_URL: 'https://provider.example/v1',
  }));
  assert.equal(compatibleProvider.audioTranscription, undefined);
});

test('S3-compatible configuration requires a bucket and paired credentials', () => {
  assert.throws(
    () => createIntegrationsRuntimeConfig(parsedEnvironment({
      STORAGE_PROVIDER: 's3',
    })),
    /STORAGE_BUCKET is required/u,
  );
  assert.throws(
    () => createIntegrationsRuntimeConfig(parsedEnvironment({
      STORAGE_PROVIDER: 's3',
      STORAGE_BUCKET: 'mana-library',
      STORAGE_ACCESS_KEY_ID: 'test-access-key',
    })),
    /credentials must be provided together/u,
  );
});

test('partial Gmail OAuth configuration and invalid encryption keys fail startup', () => {
  assert.throws(
    () => createIntegrationsRuntimeConfig(parsedEnvironment({
      GMAIL_OAUTH_CLIENT_ID: 'test-client-id',
    })),
    /requires client ID/u,
  );
  assert.throws(
    () => createIntegrationsRuntimeConfig(parsedEnvironment({
      GMAIL_OAUTH_CLIENT_ID: 'test-client-id',
      GMAIL_OAUTH_CLIENT_SECRET: 'test-client-secret',
      GMAIL_OAUTH_REDIRECT_URL: 'https://api.example.test/v1/gmail/callback',
      GMAIL_TOKEN_ENCRYPTION_KEY: Buffer.alloc(16).toString('base64'),
      WEB_APP_BASE_URL: 'https://app.example.test',
    })),
    /32-byte key/u,
  );
});
