import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import express from 'express';
import { createServer, type Server } from 'node:http';
import type { AddressInfo } from 'node:net';
import type { AppConfig } from '../src/config.js';
import type { ChatRepository } from '../src/chat/repository.js';
import type { ChatCompletionProvider } from '../src/chat/provider.js';
import { ApiError } from '../src/errors.js';
import { createAiToolsRouter } from '../src/ai/tools/routes.js';
import type { WebSearchProvider } from '../src/ai/tools/web-search-tool.js';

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
  searchConfig: {
    enabled: true,
    minimumQueryLength: 2,
    maximumResults: 4,
    timeoutMs: 1000,
  },
};

let server: Server;
let baseUrl: string;

before(async () => {
  const searchProvider: WebSearchProvider = {
    async search() {
      return [
        { title: 'Source A', url: 'https://example.com/a', snippet: 'Relevant evidence.' },
        { title: 'Unsafe', url: 'https://127.0.0.1/private', snippet: 'Not public.' },
      ];
    },
  };
  const completionProvider = {
    async stream() {
      async function* answer() {
        yield { content: 'Research summary [1].', finished: true };
      }
      return answer();
    },
  } as unknown as ChatCompletionProvider;
  const app = express();
  app.use(express.json());
  app.use(createAiToolsRouter({
    config,
    verifier: async (token) => {
      if (token !== 'valid-token') throw new Error('Invalid token.');
      return { subject: 'user-123' };
    },
    repository: {
      consumeChatQuota: async () => {},
    } as unknown as ChatRepository,
    completionProvider,
    searchProvider,
  }));
  app.use((error: unknown, _request: unknown, response: {
    status(code: number): { json(body: unknown): void };
  }, _next: unknown) => {
    if (error instanceof ApiError) {
      response.status(error.status).json({ message: error.message });
      return;
    }
    const message = error instanceof Error ? error.message : 'Unexpected error.';
    response.status(500).json({ message });
  });
  server = createServer(app);
  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
  baseUrl = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
});

after(async () => {
  await new Promise<void>((resolve, reject) => {
    server.close((error) => error ? reject(error) : resolve());
  });
});

test('web search is authenticated and removes unsafe URLs from results', async () => {
  const unauthorized = await fetch(`${baseUrl}/tools/web-search`, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ query: 'evidence' }),
  });
  assert.equal(unauthorized.status, 401);

  const response = await fetch(`${baseUrl}/tools/web-search`, {
    method: 'POST',
    headers: {
      authorization: 'Bearer valid-token',
      'content-type': 'application/json',
    },
    body: JSON.stringify({ query: 'evidence' }),
  });
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), {
    data: [{
      title: 'Source A',
      url: 'https://example.com/a',
      snippet: 'Relevant evidence.',
      trusted: false,
    }],
  });
});

test('deep research synthesizes sources and only returns safe public links', async () => {
  const response = await fetch(`${baseUrl}/tools/deep-research`, {
    method: 'POST',
    headers: {
      authorization: 'Bearer valid-token',
      'content-type': 'application/json',
    },
    body: JSON.stringify({ query: 'evidence' }),
  });
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), {
    answer: 'Research summary [1].',
    sources: [{
      title: 'Source A',
      url: 'https://example.com/a',
      snippet: 'Relevant evidence.',
    }],
  });
});
