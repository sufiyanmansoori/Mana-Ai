import assert from 'node:assert/strict';
import { test } from 'node:test';
import type { AppConfig } from '../src/config.js';
import type { ChatRepository } from '../src/chat/repository.js';
import type { ChatCompletionProvider } from '../src/chat/provider.js';
import type { ProviderMessage } from '../src/ai/providers/base-provider.provider.js';
import { ChatService } from '../src/chat/service.js';
import { chatRequestSchema } from '../src/chat/schemas.js';
import { prepareChatAttachments } from '../src/chat/attachment-content.js';
import { ApiError } from '../src/errors.js';

const config: AppConfig = {
  nodeEnv: 'test',
  host: '127.0.0.1',
  port: 3000,
  corsOrigins: [],
  databaseUrl: 'postgres://localhost/test',
  databaseSsl: 'disable',
  adminSubjects: [],
  aiProvider: 'openai-compatible',
  aiBaseUrl: 'https://provider.example/v1',
  aiModel: 'test-model',
  aiAllowedModels: ['test-model'],
  aiTimeoutMs: 1000,
  chatRateLimitPerMinute: 10,
  chatMaxInputMessages: 10,
  chatMaxMessageCharacters: 500,
  chatMaxResponseBytes: 1024,
  logLevel: 'silent',
};

test('chat service adds extracted document text and image bytes to the latest user message', async () => {
  const imageBytes = Buffer.from([0xff, 0xd8, 0xff, 0x00]);
  const input = chatRequestSchema(10, 500).parse({
    messages: [{ role: 'user', content: 'Summarize these files.' }],
    attachments: [
      {
        fileName: 'notes.txt',
        mimeType: 'text/plain',
        dataBase64: Buffer.from('Project status: ready.', 'utf8').toString('base64'),
      },
      {
        fileName: 'photo.jpg',
        mimeType: 'image/jpeg',
        dataBase64: imageBytes.toString('base64'),
      },
    ],
  });
  let capturedMessages: ProviderMessage[] = [];
  let persistedUserContent = '';
  const repository = {
    consumeChatQuota: async () => {},
    saveTurn: async (turn: { userContent: string }) => {
      persistedUserContent = turn.userContent;
    },
  } as unknown as ChatRepository;
  const provider: ChatCompletionProvider = {
    async stream(_model, messages) {
      capturedMessages = messages;
      async function* chunks() {
        yield { content: 'Summary', finished: true };
      }
      return chunks();
    },
  };
  const service = new ChatService(config, repository, provider);
  const completion = await service.prepare('subject', input, new AbortController().signal);

  const userMessage = capturedMessages.at(-1);
  assert.ok(userMessage);
  assert.match(userMessage.content, /Summarize these files\./u);
  assert.match(userMessage.content, /Project status: ready\./u);
  assert.deepEqual(userMessage.images, [{
    mimeType: 'image/jpeg',
    dataBase64: imageBytes.toString('base64'),
  }]);

  await completion.persist('Summary');
  assert.equal(persistedUserContent, 'Summarize these files.');
});

test('attachment parser rejects image payloads whose bytes do not match the MIME type', async () => {
  await assert.rejects(
    prepareChatAttachments([{
      fileName: 'fake.png',
      mimeType: 'image/png',
      dataBase64: Buffer.from('not an image').toString('base64'),
    }]),
    (error: unknown) =>
      error instanceof ApiError && error.code === 'invalid_attachment',
  );
});

test('attachment parser extracts text from PDFs', async () => {
  const pdf = createPdf('Readable PDF attachment.');
  const prepared = await prepareChatAttachments([{
    fileName: 'report.pdf',
    mimeType: 'application/pdf',
    dataBase64: pdf.toString('base64'),
  }]);

  assert.match(prepared.textContext, /Readable PDF attachment\./u);
});

test('attachment parser enforces per-file byte limits', async () => {
  const oversized = Buffer.alloc(4 * 1024 * 1024 + 1).toString('base64');
  await assert.rejects(
    prepareChatAttachments([{
      fileName: 'large.txt',
      mimeType: 'text/plain',
      dataBase64: oversized,
    }]),
    (error: unknown) =>
      error instanceof ApiError &&
      error.status === 413 &&
      error.code === 'attachment_too_large',
  );
});

function createPdf(text: string): Buffer {
  const stream = `BT /F1 14 Tf 20 80 Td (${text}) Tj ET`;
  const objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 144] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    `<< /Length ${Buffer.byteLength(stream)} >>\nstream\n${stream}\nendstream`,
  ];
  let document = '%PDF-1.4\n';
  const offsets = [0];
  for (const [index, object] of objects.entries()) {
    offsets.push(Buffer.byteLength(document));
    document += `${index + 1} 0 obj\n${object}\nendobj\n`;
  }
  const xrefOffset = Buffer.byteLength(document);
  document += `xref\n0 ${objects.length + 1}\n0000000000 65535 f \n`;
  for (const offset of offsets.slice(1)) {
    document += `${offset.toString().padStart(10, '0')} 00000 n \n`;
  }
  document += `trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n`;
  document += `startxref\n${xrefOffset}\n%%EOF\n`;
  return Buffer.from(document, 'utf8');
}
