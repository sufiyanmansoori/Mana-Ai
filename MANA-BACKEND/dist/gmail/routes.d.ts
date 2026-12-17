import { Router } from 'express';
import type { TokenVerifier } from '../auth/tokens.js';
import { GmailIntegrationService } from './service.js';
export declare function createGmailRouter(dependencies: {
    verifier: TokenVerifier;
    service?: GmailIntegrationService;
}): Router;
