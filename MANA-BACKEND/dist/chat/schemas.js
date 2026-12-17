import { z } from 'zod';
import { LIMITS } from '../constants/limits.js';
import { REGEX } from '../constants/regex.js';
const ModelNameSchema = z.string()
    .trim()
    .min(LIMITS.modelIdCharacters.min)
    .max(LIMITS.modelIdCharacters.max)
    .regex(REGEX.modelId);
const ChatAttachmentSchema = z.object({
    fileName: z.string().trim().min(1).max(255).refine((name) => !/[\\/\0\r\n]/u.test(name) && name !== '.' && name !== '..'),
    mimeType: z.enum([
        'image/jpeg',
        'image/png',
        'image/webp',
        'application/pdf',
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'text/plain',
        'text/markdown',
        'text/csv',
        'application/json',
        'audio/mpeg',
        'audio/wav',
        'audio/mp4',
        'audio/ogg',
        'audio/webm',
        'video/mp4',
        'video/webm',
        'video/quicktime',
    ]),
    dataBase64: z.string().min(4).max(5_600_000).regex(/^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/u),
}).strict();
export function chatRequestSchema(maxMessages, maxCharacters) {
    return z.object({
        model: ModelNameSchema.optional(),
        stream: z.literal(true).default(true),
        conversation_id: z.string().uuid().optional(),
        attachments: z.array(ChatAttachmentSchema).max(4).default([]),
        messages: z.array(z.object({
            role: z.enum(['system', 'user', 'assistant']),
            content: z.string().min(1).max(maxCharacters),
        }).strict()).min(1).max(maxMessages).refine((messages) => messages.some((message) => message.role === 'user'), 'At least one user message is required.'),
    }).strict().superRefine((request, context) => {
        const totalBytes = request.attachments.reduce((total, attachment) => {
            const padding = attachment.dataBase64.endsWith('==')
                ? 2
                : attachment.dataBase64.endsWith('=')
                    ? 1
                    : 0;
            return total + Math.floor(attachment.dataBase64.length * 3 / 4) - padding;
        }, 0);
        if (totalBytes > 6 * 1024 * 1024) {
            context.addIssue({
                code: 'custom',
                path: ['attachments'],
                message: 'Attached files exceed the 6 MB total limit.',
            });
        }
    });
}
export const RenameConversationSchema = z.object({
    title: z.string().trim()
        .min(LIMITS.conversationTitleCharacters.min)
        .max(LIMITS.conversationTitleCharacters.max),
}).strict();
export const ListQuerySchema = z.object({
    page: z.coerce.number().int()
        .min(LIMITS.conversationPage.min).max(LIMITS.conversationPage.max)
        .default(LIMITS.conversationPage.default),
    limit: z.coerce.number().int()
        .min(LIMITS.conversationPageSize.min).max(LIMITS.conversationPageSize.max)
        .default(LIMITS.conversationPageSize.default),
    q: z.string().trim().min(1).max(120).optional(),
    folder_id: z.string().uuid().optional(),
    pinned: z.enum(['true', 'false']).transform((value) => value === 'true').optional(),
});
export const FolderSchema = z.object({
    name: z.string().trim()
        .min(LIMITS.folderNameCharacters.min).max(LIMITS.folderNameCharacters.max),
}).strict();
export const PinConversationSchema = z.object({
    pinned: z.boolean(),
}).strict();
export const ConversationFolderAssignmentSchema = z.object({
    folder_id: z.string().uuid().nullable(),
}).strict();
export const MessageQuerySchema = z.object({
    limit: z.coerce.number().int()
        .min(LIMITS.messagePageSize.min).max(LIMITS.messagePageSize.max)
        .default(LIMITS.messagePageSize.max),
});
//# sourceMappingURL=schemas.js.map