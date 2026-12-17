import assert from 'node:assert/strict';
import test from 'node:test';
import { TavilySearchProvider } from '../src/ai/tools/tavily-search.provider.js';
import { ApiError } from '../src/errors.js';

test('Tavily search sends the query and returns validated sources', async () => {
  let url = '';
  let requestBody: Record<string, unknown> = {};
  const provider = new TavilySearchProvider(
    'test-key',
    'https://search.example',
    async (input, init) => {
      url = String(input);
      requestBody = JSON.parse(String(init?.body)) as Record<string, unknown>;
      return new Response(JSON.stringify({
        results: [{
          title: 'Result title',
          url: 'https://example.com/article',
          content: 'Useful excerpt.',
        }],
      }), { status: 200 });
    },
  );
  const results = await provider.search('latest research', new AbortController().signal);
  assert.equal(url, 'https://search.example/search');
  assert.equal(requestBody.query, 'latest research');
  assert.equal(requestBody.api_key, 'test-key');
  assert.deepEqual(results, [{
    title: 'Result title',
    url: 'https://example.com/article',
    snippet: 'Useful excerpt.',
  }]);
});

test('Tavily provider failures have safe, retryable API errors', async () => {
  const provider = new TavilySearchProvider(
    'test-key',
    'https://search.example',
    async () => new Response('', { status: 429 }),
  );
  await assert.rejects(
    provider.search('query', new AbortController().signal),
    (error: unknown) =>
      error instanceof ApiError &&
      error.status === 503 &&
      error.code === 'web_search_busy',
  );
});
