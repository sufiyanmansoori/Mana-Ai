import { createCipheriv, createDecipheriv, createHash, randomBytes } from 'node:crypto';
import type { Pool } from 'pg';
import { z } from 'zod';
import type { IntegrationsRuntimeConfig } from '../config/integrations.js';
import { ApiError } from '../errors.js';

const TokenResponseSchema = z.object({
  access_token: z.string().min(1),
  expires_in: z.number().int().positive(),
  refresh_token: z.string().optional(),
  scope: z.string().optional(),
  token_type: z.string().optional(),
});

const GmailProfileSchema = z.object({
  emailAddress: z.string().email(),
});

const GmailMessageListSchema = z.object({
  messages: z.array(z.object({ id: z.string().min(1) })).optional(),
});

const GmailMessageSchema = z.object({
  id: z.string().min(1),
  threadId: z.string().optional(),
  snippet: z.string().default(''),
  internalDate: z.string().optional(),
  payload: z.object({
    headers: z.array(z.object({
      name: z.string(),
      value: z.string(),
    })).optional(),
  }).optional(),
});

interface GoogleTokens {
  accessToken: string;
  refreshToken: string;
  expiresAt: number;
}

interface GmailConnectionRow {
  email_address: string;
  encrypted_tokens: Buffer;
  nonce: Buffer;
  auth_tag: Buffer;
  token_expires_at: Date;
}

export class GmailIntegrationService {
  private readonly encryptionKey: Buffer;

  constructor(
    private readonly pool: Pool,
    private readonly config: NonNullable<IntegrationsRuntimeConfig['gmail']>,
    private readonly fetchImplementation: typeof fetch = fetch,
  ) {
    this.encryptionKey = Buffer.from(config.tokenEncryptionKey, 'base64');
    if (this.encryptionKey.byteLength !== 32) {
      throw new Error('Gmail token encryption key must decode to 32 bytes.');
    }
  }

  async createAuthorizationUrl(ownerSubject: string): Promise<string> {
    const state = randomBytes(32).toString('base64url');
    const stateHash = createHash('sha256').update(state).digest('hex');
    await this.pool.query('DELETE FROM gmail_oauth_states WHERE expires_at <= now()');
    await this.pool.query(
      `INSERT INTO gmail_oauth_states (state_hash, owner_subject, expires_at)
       VALUES ($1, $2, now() + interval '10 minutes')`,
      [stateHash, ownerSubject],
    );
    const url = new URL('https://accounts.google.com/o/oauth2/v2/auth');
    url.searchParams.set('client_id', this.config.clientId);
    url.searchParams.set('redirect_uri', this.config.redirectUrl);
    url.searchParams.set('response_type', 'code');
    url.searchParams.set('scope', 'https://www.googleapis.com/auth/gmail.readonly');
    url.searchParams.set('access_type', 'offline');
    url.searchParams.set('prompt', 'consent');
    url.searchParams.set('include_granted_scopes', 'true');
    url.searchParams.set('state', state);
    return url.toString();
  }

  async completeAuthorization(state: string, code: string): Promise<void> {
    const ownerSubject = await this.consumeAuthorizationState(state);
    const tokens = await this.exchangeAuthorizationCode(code);
    if (!tokens.refresh_token) {
      throw new ApiError(
        502,
        'gmail_refresh_token_missing',
        'Google did not provide a refresh token. Revoke the app in Google Account settings and try connecting again.',
      );
    }
    if (
      !tokens.scope?.split(/\s+/u).includes('https://www.googleapis.com/auth/gmail.readonly')
    ) {
      throw new ApiError(403, 'gmail_read_scope_missing', 'Google did not grant read-only Gmail access.');
    }

    const profileResponse = await this.googleRequest(
      'https://gmail.googleapis.com/gmail/v1/users/me/profile',
      tokens.access_token,
    );
    const profilePayload = await readJson(profileResponse);
    const profile = GmailProfileSchema.safeParse(profilePayload);
    if (!profile.success) {
      throw new ApiError(502, 'invalid_gmail_profile', 'Google returned an invalid Gmail profile.');
    }

    const savedTokens: GoogleTokens = {
      accessToken: tokens.access_token,
      refreshToken: tokens.refresh_token,
      expiresAt: Date.now() + tokens.expires_in * 1000,
    };
    const encrypted = this.encryptTokens(savedTokens, ownerSubject);
    await this.pool.query(
      `INSERT INTO gmail_connections
        (owner_subject, email_address, encrypted_tokens, nonce, auth_tag, token_expires_at)
       VALUES ($1, $2, $3, $4, $5, to_timestamp($6 / 1000.0))
       ON CONFLICT (owner_subject)
       DO UPDATE SET
         email_address = EXCLUDED.email_address,
         encrypted_tokens = EXCLUDED.encrypted_tokens,
         nonce = EXCLUDED.nonce,
         auth_tag = EXCLUDED.auth_tag,
         token_expires_at = EXCLUDED.token_expires_at,
         updated_at = now()`,
      [
        ownerSubject,
        profile.data.emailAddress,
        encrypted.ciphertext,
        encrypted.nonce,
        encrypted.authTag,
        savedTokens.expiresAt,
      ],
    );
  }

  async consumeAuthorizationState(state: string): Promise<string> {
    const stateHash = createHash('sha256').update(state).digest('hex');
    const consumed = await this.pool.query<{
      owner_subject: string;
      expires_at: Date;
    }>(
      `DELETE FROM gmail_oauth_states
       WHERE state_hash = $1
       RETURNING owner_subject, expires_at`,
      [stateHash],
    );
    const stateRow = consumed.rows[0];
    if (!stateRow || stateRow.expires_at.getTime() <= Date.now()) {
      throw new ApiError(400, 'invalid_gmail_oauth_state', 'The Gmail authorization request expired. Please try again.');
    }
    return stateRow.owner_subject;
  }

  async getConnectedEmail(ownerSubject: string): Promise<string | null> {
    const result = await this.pool.query<{ email_address: string }>(
      'SELECT email_address FROM gmail_connections WHERE owner_subject = $1',
      [ownerSubject],
    );
    return result.rows[0]?.email_address ?? null;
  }

  async disconnect(ownerSubject: string): Promise<void> {
    await this.pool.query('DELETE FROM gmail_connections WHERE owner_subject = $1', [ownerSubject]);
  }

  async searchMessages(ownerSubject: string, query: string): Promise<{
    email: string;
    messages: Array<{
      id: string;
      threadId: string | null;
      from: string;
      subject: string;
      date: string;
      snippet: string;
    }>;
  }> {
    const connection = await this.getTokens(ownerSubject);
    if (!connection) {
      throw new ApiError(409, 'gmail_not_connected', 'Connect a Gmail account before searching email.');
    }
    const listUrl = new URL('https://gmail.googleapis.com/gmail/v1/users/me/messages');
    listUrl.searchParams.set('q', query);
    listUrl.searchParams.set('maxResults', '10');
    const listResponse = await this.googleRequest(listUrl.toString(), connection.tokens.accessToken);
    const listPayload = GmailMessageListSchema.safeParse(await readJson(listResponse));
    if (!listPayload.success) {
      throw new ApiError(502, 'invalid_gmail_response', 'Google returned an invalid message list.');
    }
    const messages = await Promise.all((listPayload.data.messages ?? []).map(async ({ id }) => {
      const messageUrl = new URL(
        `https://gmail.googleapis.com/gmail/v1/users/me/messages/${encodeURIComponent(id)}`,
      );
      messageUrl.searchParams.set('format', 'metadata');
      messageUrl.searchParams.append('metadataHeaders', 'From');
      messageUrl.searchParams.append('metadataHeaders', 'Subject');
      messageUrl.searchParams.append('metadataHeaders', 'Date');
      const response = await this.googleRequest(messageUrl.toString(), connection.tokens.accessToken);
      const parsed = GmailMessageSchema.safeParse(await readJson(response));
      if (!parsed.success) {
        throw new ApiError(502, 'invalid_gmail_response', 'Google returned an invalid email message.');
      }
      const header = (name: string) => parsed.data.payload?.headers?.find(
        (item) => item.name.toLowerCase() === name.toLowerCase(),
      )?.value ?? '';
      return {
        id: parsed.data.id,
        threadId: parsed.data.threadId ?? null,
        from: header('From').slice(0, 1000),
        subject: header('Subject').slice(0, 1000),
        date: header('Date').slice(0, 200),
        snippet: parsed.data.snippet.slice(0, 2000),
      };
    }));
    return { email: connection.email, messages };
  }

  private async getTokens(ownerSubject: string): Promise<{
    email: string;
    tokens: GoogleTokens;
  } | null> {
    const result = await this.pool.query<GmailConnectionRow>(
      `SELECT email_address, encrypted_tokens, nonce, auth_tag, token_expires_at
       FROM gmail_connections WHERE owner_subject = $1`,
      [ownerSubject],
    );
    const row = result.rows[0];
    if (!row) return null;
    let tokens = this.decryptTokens(row, ownerSubject);
    if (tokens.expiresAt <= Date.now() + 60_000) {
      const refreshed = await this.refreshAccessToken(tokens.refreshToken);
      tokens = {
        accessToken: refreshed.access_token,
        refreshToken: tokens.refreshToken,
        expiresAt: Date.now() + refreshed.expires_in * 1000,
      };
      const encrypted = this.encryptTokens(tokens, ownerSubject);
      await this.pool.query(
        `UPDATE gmail_connections
         SET encrypted_tokens = $2, nonce = $3, auth_tag = $4,
             token_expires_at = to_timestamp($5 / 1000.0), updated_at = now()
         WHERE owner_subject = $1`,
        [ownerSubject, encrypted.ciphertext, encrypted.nonce, encrypted.authTag, tokens.expiresAt],
      );
    }
    return { email: row.email_address, tokens };
  }

  private async exchangeAuthorizationCode(code: string) {
    const body = new URLSearchParams({
      code,
      client_id: this.config.clientId,
      client_secret: this.config.clientSecret,
      redirect_uri: this.config.redirectUrl,
      grant_type: 'authorization_code',
    });
    const response = await this.fetchGoogle(
      'https://oauth2.googleapis.com/token',
      {
        method: 'POST',
        headers: { 'content-type': 'application/x-www-form-urlencoded' },
        body,
      },
    );
    const parsed = TokenResponseSchema.safeParse(await readJson(response));
    if (!parsed.success) {
      throw new ApiError(502, 'gmail_token_exchange_failed', 'Google could not complete Gmail authorization.');
    }
    return parsed.data;
  }

  private async refreshAccessToken(refreshToken: string) {
    const body = new URLSearchParams({
      client_id: this.config.clientId,
      client_secret: this.config.clientSecret,
      refresh_token: refreshToken,
      grant_type: 'refresh_token',
    });
    const response = await this.fetchGoogle(
      'https://oauth2.googleapis.com/token',
      {
        method: 'POST',
        headers: { 'content-type': 'application/x-www-form-urlencoded' },
        body,
      },
    );
    const parsed = TokenResponseSchema.safeParse(await readJson(response));
    if (!parsed.success) {
      throw new ApiError(502, 'gmail_token_refresh_failed', 'Google could not refresh Gmail access.');
    }
    return parsed.data;
  }

  private async googleRequest(url: string, accessToken: string): Promise<Response> {
    return this.fetchGoogle(url, {
      headers: { authorization: `Bearer ${accessToken}` },
    });
  }

  private async fetchGoogle(url: string, init: RequestInit): Promise<Response> {
    let response: Response;
    try {
      response = await this.fetchImplementation(url, {
        ...init,
        signal: AbortSignal.timeout(12_000),
      });
    } catch {
      throw new ApiError(502, 'gmail_unavailable', 'Google Gmail could not be reached.');
    }
    if (!response.ok) {
      await response.body?.cancel();
      throw new ApiError(
        response.status === 401 ? 401 : response.status === 429 ? 503 : 502,
        response.status === 401 ? 'gmail_authentication_failed' : 'gmail_request_failed',
        response.status === 429
          ? 'Google Gmail is busy. Please retry shortly.'
          : 'Google Gmail could not complete this request.',
      );
    }
    return response;
  }

  private encryptTokens(tokens: GoogleTokens, ownerSubject: string): {
    ciphertext: Buffer;
    nonce: Buffer;
    authTag: Buffer;
  } {
    const nonce = randomBytes(12);
    const cipher = createCipheriv('aes-256-gcm', this.encryptionKey, nonce);
    cipher.setAAD(Buffer.from(ownerSubject));
    const ciphertext = Buffer.concat([
      cipher.update(JSON.stringify(tokens), 'utf8'),
      cipher.final(),
    ]);
    return { ciphertext, nonce, authTag: cipher.getAuthTag() };
  }

  private decryptTokens(row: GmailConnectionRow, ownerSubject: string): GoogleTokens {
    try {
      const decipher = createDecipheriv('aes-256-gcm', this.encryptionKey, row.nonce);
      decipher.setAAD(Buffer.from(ownerSubject));
      decipher.setAuthTag(row.auth_tag);
      const plaintext = Buffer.concat([
        decipher.update(row.encrypted_tokens),
        decipher.final(),
      ]).toString('utf8');
      const parsed: unknown = JSON.parse(plaintext);
      const result = z.object({
        accessToken: z.string().min(1),
        refreshToken: z.string().min(1),
        expiresAt: z.number().int().positive(),
      }).safeParse(parsed);
      if (!result.success) throw new Error('Invalid encrypted token format.');
      return result.data;
    } catch {
      throw new ApiError(500, 'gmail_token_decryption_failed', 'Stored Gmail credentials could not be read.');
    }
  }
}

async function readJson(response: Response): Promise<unknown> {
  try {
    return await response.json();
  } catch {
    throw new ApiError(502, 'invalid_google_response', 'Google returned an invalid response.');
  }
}
