import type { ParsedEnvironment } from './env-schema.js';

export interface IntegrationsRuntimeConfig {
  webSearch?: {
    apiKey: string;
    baseUrl: string;
  };
  audioTranscription?: {
    apiKey: string;
    baseUrl: string;
    model: string;
  };
  videoUnderstanding?: {
    apiKey: string;
    model: string;
  };
  gmail?: {
    clientId: string;
    clientSecret: string;
    redirectUrl: string;
    tokenEncryptionKey: string;
    webAppBaseUrl: string;
  };
  storage: {
    provider: ParsedEnvironment['STORAGE_PROVIDER'];
    localDirectory: string;
    maxUploadBytes: number;
    allowedMimeTypes: string[];
    bucket?: string;
    region?: string;
    endpoint?: string;
    accessKeyId?: string;
    secretAccessKey?: string;
  };
}

export function createIntegrationsRuntimeConfig(
  env: ParsedEnvironment,
): IntegrationsRuntimeConfig {
  const usesOpenAiEndpoint = env.AI_PROVIDER === 'openai' &&
    (!env.AI_BASE_URL || new URL(env.AI_BASE_URL).origin === 'https://api.openai.com');
  const transcriptionApiKey = env.MEDIA_TRANSCRIPTION_API_KEY ??
    (usesOpenAiEndpoint
      ? env.AI_API_KEY
      : undefined);
  const geminiApiKey = env.MEDIA_GEMINI_API_KEY ??
    (env.AI_PROVIDER === 'gemini' ? env.AI_API_KEY : undefined);
  const gmailValues = [
    env.GMAIL_OAUTH_CLIENT_ID,
    env.GMAIL_OAUTH_CLIENT_SECRET,
    env.GMAIL_OAUTH_REDIRECT_URL,
    env.GMAIL_TOKEN_ENCRYPTION_KEY,
    env.WEB_APP_BASE_URL,
  ];
  if (gmailValues.some(Boolean) && gmailValues.some((value) => !value)) {
    throw new Error(
      'Gmail integration requires client ID, client secret, redirect URL, token encryption key, and web app URL.',
    );
  }
  if (
    env.GMAIL_TOKEN_ENCRYPTION_KEY &&
    Buffer.from(env.GMAIL_TOKEN_ENCRYPTION_KEY, 'base64').length !== 32
  ) {
    throw new Error('GMAIL_TOKEN_ENCRYPTION_KEY must be a base64-encoded 32-byte key.');
  }
  if (env.STORAGE_PROVIDER === 's3' && !env.STORAGE_BUCKET) {
    throw new Error('STORAGE_BUCKET is required when STORAGE_PROVIDER is s3.');
  }
  if (
    (env.STORAGE_ACCESS_KEY_ID && !env.STORAGE_SECRET_ACCESS_KEY) ||
    (!env.STORAGE_ACCESS_KEY_ID && env.STORAGE_SECRET_ACCESS_KEY)
  ) {
    throw new Error('S3-compatible storage credentials must be provided together.');
  }
  if (
    env.NODE_ENV === 'production' &&
    env.STORAGE_ENDPOINT &&
    new URL(env.STORAGE_ENDPOINT).protocol !== 'https:'
  ) {
    throw new Error('STORAGE_ENDPOINT must use HTTPS in production.');
  }
  if (
    env.NODE_ENV === 'production' &&
    [env.TAVILY_BASE_URL, env.MEDIA_TRANSCRIPTION_BASE_URL]
      .filter((url): url is string => Boolean(url))
      .some((url) => new URL(url).protocol !== 'https:')
  ) {
    throw new Error('Configured media and search provider URLs must use HTTPS in production.');
  }

  return {
    ...(env.TAVILY_API_KEY
      ? {
          webSearch: {
            apiKey: env.TAVILY_API_KEY,
            baseUrl: env.TAVILY_BASE_URL ?? 'https://api.tavily.com',
          },
        }
      : {}),
    ...(transcriptionApiKey
      ? {
          audioTranscription: {
            apiKey: transcriptionApiKey,
            baseUrl:
              env.MEDIA_TRANSCRIPTION_BASE_URL ??
              'https://api.openai.com/v1/audio/transcriptions',
            model: env.MEDIA_TRANSCRIPTION_MODEL ?? 'whisper-1',
          },
        }
      : {}),
    ...(geminiApiKey
      ? {
          videoUnderstanding: {
            apiKey: geminiApiKey,
            model: env.MEDIA_GEMINI_MODEL,
          },
        }
      : {}),
    ...(env.GMAIL_OAUTH_CLIENT_ID &&
    env.GMAIL_OAUTH_CLIENT_SECRET &&
    env.GMAIL_OAUTH_REDIRECT_URL &&
    env.GMAIL_TOKEN_ENCRYPTION_KEY &&
    env.WEB_APP_BASE_URL
      ? {
          gmail: {
            clientId: env.GMAIL_OAUTH_CLIENT_ID,
            clientSecret: env.GMAIL_OAUTH_CLIENT_SECRET,
            redirectUrl: env.GMAIL_OAUTH_REDIRECT_URL,
            tokenEncryptionKey: env.GMAIL_TOKEN_ENCRYPTION_KEY,
            webAppBaseUrl: env.WEB_APP_BASE_URL,
          },
        }
      : {}),
    storage: {
      provider: env.STORAGE_PROVIDER,
      localDirectory: env.STORAGE_LOCAL_DIRECTORY,
      maxUploadBytes: env.STORAGE_MAX_UPLOAD_BYTES,
      allowedMimeTypes: [...new Set(env.STORAGE_ALLOWED_MIME_TYPES
        .split(',')
        .map((mimeType) => mimeType.trim().toLowerCase())
        .filter(Boolean))],
      ...(env.STORAGE_BUCKET ? { bucket: env.STORAGE_BUCKET } : {}),
      ...(env.AWS_REGION ? { region: env.AWS_REGION } : {}),
      ...(env.STORAGE_ENDPOINT ? { endpoint: env.STORAGE_ENDPOINT } : {}),
      ...(env.STORAGE_ACCESS_KEY_ID
        ? { accessKeyId: env.STORAGE_ACCESS_KEY_ID }
        : {}),
      ...(env.STORAGE_SECRET_ACCESS_KEY
        ? { secretAccessKey: env.STORAGE_SECRET_ACCESS_KEY }
        : {}),
    },
  };
}
