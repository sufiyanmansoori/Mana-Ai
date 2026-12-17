import type { ProviderImage } from '../ai/providers/base-provider.provider.js';
import type { IntegrationsRuntimeConfig } from '../config/integrations.js';
export interface ChatAttachmentInput {
    fileName: string;
    mimeType: string;
    dataBase64: string;
}
export interface PreparedChatAttachments {
    images: ProviderImage[];
    textContext: string;
}
export declare function prepareChatAttachments(attachments: readonly ChatAttachmentInput[], integrations?: IntegrationsRuntimeConfig, signal?: AbortSignal, fetchImplementation?: typeof fetch): Promise<PreparedChatAttachments>;
