import assert from 'node:assert/strict';
import type { Pool } from 'pg';
import test from 'node:test';
import { GmailIntegrationService } from '../src/gmail/service.js';

const gmailConfig = {
  clientId: 'client-id',
  clientSecret: 'client-secret',
  redirectUrl: 'https://api.example.test/v1/gmail/callback',
  tokenEncryptionKey: Buffer.alloc(32, 7).toString('base64'),
  webAppBaseUrl: 'https://app.example.test',
};

function createPoolDouble() {
  const states = new Map<string, { owner: string; expiresAt: Date }>();
  const queries: Array<{ text: string; values: unknown[] }> = [];
  let connection: {
    email: string;
    ciphertext: Buffer;
    nonce: Buffer;
    authTag: Buffer;
    expiresAt: Date;
  } | undefined;
  const pool = {
    async query(text: string, values: unknown[] = []) {
      queries.push({ text, values });
      if (text.startsWith('DELETE FROM gmail_oauth_states WHERE expires_at')) {
        return { rows: [], rowCount: 0 };
      }
      if (text.startsWith('INSERT INTO gmail_oauth_states')) {
        states.set(String(values[0]), {
          owner: String(values[1]),
          expiresAt: new Date(Date.now() + 10 * 60_000),
        });
        return { rows: [], rowCount: 1 };
      }
      if (text.includes('DELETE FROM gmail_oauth_states') && text.includes('RETURNING')) {
        const row = states.get(String(values[0]));
        states.delete(String(values[0]));
        return {
          rows: row ? [{
            owner_subject: row.owner,
            expires_at: row.expiresAt,
          }] : [],
          rowCount: row ? 1 : 0,
        };
      }
      if (text.startsWith('INSERT INTO gmail_connections')) {
        connection = {
          email: String(values[1]),
          ciphertext: Buffer.from(values[2] as Uint8Array),
          nonce: Buffer.from(values[3] as Uint8Array),
          authTag: Buffer.from(values[4] as Uint8Array),
          expiresAt: new Date(Number(values[5])),
        };
        return { rows: [], rowCount: 1 };
      }
      if (text.startsWith('SELECT email_address FROM gmail_connections')) {
        return {
          rows: connection ? [{ email_address: connection.email }] : [],
          rowCount: connection ? 1 : 0,
        };
      }
      return { rows: [], rowCount: 0 };
    },
  };
  return {
    pool: pool as unknown as Pool,
    states,
    queries,
    get connection() {
      return connection;
    },
  };
}

test('Gmail OAuth requests only read-only scope and consumes state once', async () => {
  const database = createPoolDouble();
  const service = new GmailIntegrationService(database.pool, gmailConfig);
  const authorizationUrl = new URL(await service.createAuthorizationUrl('user-123'));
  assert.equal(authorizationUrl.origin, 'https://accounts.google.com');
  assert.equal(
    authorizationUrl.searchParams.get('scope'),
    'https://www.googleapis.com/auth/gmail.readonly',
  );
  const state = authorizationUrl.searchParams.get('state');
  assert.ok(state);
  assert.equal(await service.consumeAuthorizationState(state), 'user-123');
  await assert.rejects(
    service.consumeAuthorizationState(state),
    (error: unknown) =>
      error instanceof Error &&
      error.message.includes('authorization request expired'),
  );
});

test('Gmail authorization encrypts tokens before storing them', async () => {
  const database = createPoolDouble();
  const fetchImplementation: typeof fetch = async (input, init) => {
    const url = String(input);
    if (url === 'https://oauth2.googleapis.com/token') {
      assert.match(String(init?.body), /code=oauth-code/u);
      return new Response(JSON.stringify({
        access_token: 'plain-access-token',
        refresh_token: 'plain-refresh-token',
        expires_in: 3600,
        scope: 'https://www.googleapis.com/auth/gmail.readonly',
      }), { status: 200 });
    }
    if (url.endsWith('/users/me/profile')) {
      assert.equal(new Headers(init?.headers).get('authorization'), 'Bearer plain-access-token');
      return new Response(JSON.stringify({ emailAddress: 'user@example.com' }), { status: 200 });
    }
    throw new Error('Unexpected Google API request.');
  };
  const service = new GmailIntegrationService(
    database.pool,
    gmailConfig,
    fetchImplementation,
  );
  const authorizationUrl = new URL(await service.createAuthorizationUrl('user-456'));
  await service.completeAuthorization(
    authorizationUrl.searchParams.get('state')!,
    'oauth-code',
  );

  assert.equal(await service.getConnectedEmail('user-456'), 'user@example.com');
  assert.ok(database.connection);
  assert.equal(database.connection.ciphertext.includes(Buffer.from('plain-refresh-token')), false);
  assert.equal(database.connection.nonce.byteLength, 12);
  assert.equal(database.connection.authTag.byteLength, 16);
});
