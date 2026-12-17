import assert from 'node:assert/strict';
import test from 'node:test';
import type { IntegrationsRuntimeConfig } from '../src/config/integrations.js';
import { prepareChatAttachments } from '../src/chat/attachment-content.js';
import { ApiError } from '../src/errors.js';

const storage: IntegrationsRuntimeConfig['storage'] = {
  provider: 'local',
  localDirectory: '.test-uploads',
  maxUploadBytes: 1024,
  allowedMimeTypes: [],
};

test('audio attachments are transcribed through the configured provider', async () => {
  let observedModel = '';
  let observedAuthorization = '';
  const fetchImplementation: typeof fetch = async (_input, init) => {
    const body = init?.body;
    assert.ok(body instanceof FormData);
    observedModel = String(body.get('model'));
    observedAuthorization = new Headers(init?.headers).get('authorization') ?? '';
    return new Response(JSON.stringify({ text: 'A spoken question.' }), {
      status: 200,
      headers: { 'content-type': 'application/json' },
    });
  };
  const result = await prepareChatAttachments(
    [{
      fileName: 'question.mp3',
      mimeType: 'audio/mpeg',
      dataBase64: Buffer.from('audio-data').toString('base64'),
    }],
    {
      storage,
      audioTranscription: {
        apiKey: 'test-key',
        baseUrl: 'https://transcription.example/v1/audio/transcriptions',
        model: 'whisper-test',
      },
    },
    undefined,
    fetchImplementation,
  );
  assert.equal(observedModel, 'whisper-test');
  assert.equal(observedAuthorization, 'Bearer test-key');
  assert.match(result.textContext, /A spoken question/u);
});

test('video attachments use Gemini multimodal analysis without putting its key in the URL', async () => {
  let observedUrl = '';
  let observedKey = '';
  let observedPayload = '';
  const fetchImplementation: typeof fetch = async (input, init) => {
    observedUrl = String(input);
    observedKey = new Headers(init?.headers).get('x-goog-api-key') ?? '';
    observedPayload = String(init?.body);
    return new Response(JSON.stringify({
      candidates: [{ content: { parts: [{ text: 'A person walks into the room.' }] } }],
    }), {
      status: 200,
      headers: { 'content-type': 'application/json' },
    });
  };
  const result = await prepareChatAttachments(
    [{
      fileName: 'scene.mp4',
      mimeType: 'video/mp4',
      dataBase64: Buffer.from('video-data').toString('base64'),
    }],
    {
      storage,
      videoUnderstanding: {
        apiKey: 'gemini-test-key',
        model: 'gemini-test',
      },
    },
    undefined,
    fetchImplementation,
  );
  assert.equal(observedUrl, 'https://generativelanguage.googleapis.com/v1beta/models/gemini-test:generateContent');
  assert.equal(observedKey, 'gemini-test-key');
  assert.equal(new URL(observedUrl).search, '');
  assert.match(observedPayload, /"mime_type":"video\/mp4"/u);
  assert.match(result.textContext, /A person walks into the room/u);
});

test('audio and video attachments fail explicitly when their provider is not configured', async () => {
  for (const mimeType of ['audio/mpeg', 'video/mp4']) {
    await assert.rejects(
      prepareChatAttachments(
        [{
          fileName: `attachment.${mimeType.startsWith('audio') ? 'mp3' : 'mp4'}`,
          mimeType,
          dataBase64: Buffer.from('media').toString('base64'),
        }],
        { storage },
      ),
      (error: unknown) =>
        error instanceof ApiError &&
        [
          'audio_transcription_not_configured',
          'video_understanding_not_configured',
        ].includes(error.code),
    );
  }
});
