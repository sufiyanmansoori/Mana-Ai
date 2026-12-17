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
export declare function createIntegrationsRuntimeConfig(env: ParsedEnvironment): IntegrationsRuntimeConfig;
