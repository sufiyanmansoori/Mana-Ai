import type { Pool } from 'pg';
import type { IntegrationsRuntimeConfig } from '../config/integrations.js';
export declare class GmailIntegrationService {
    private readonly pool;
    private readonly config;
    private readonly fetchImplementation;
    private readonly encryptionKey;
    constructor(pool: Pool, config: NonNullable<IntegrationsRuntimeConfig['gmail']>, fetchImplementation?: typeof fetch);
    createAuthorizationUrl(ownerSubject: string): Promise<string>;
    completeAuthorization(state: string, code: string): Promise<void>;
    consumeAuthorizationState(state: string): Promise<string>;
    getConnectedEmail(ownerSubject: string): Promise<string | null>;
    disconnect(ownerSubject: string): Promise<void>;
    searchMessages(ownerSubject: string, query: string): Promise<{
        email: string;
        messages: Array<{
            id: string;
            threadId: string | null;
            from: string;
            subject: string;
            date: string;
            snippet: string;
        }>;
    }>;
    private getTokens;
    private exchangeAuthorizationCode;
    private refreshAccessToken;
    private googleRequest;
    private fetchGoogle;
    private encryptTokens;
    private decryptTokens;
}
