import { Router } from 'express';
import { z } from 'zod';
import { requireAuthentication } from '../auth/middleware.js';
import { ApiError } from '../errors.js';
const CallbackQuerySchema = z.object({
    state: z.string().min(32).max(256),
    code: z.string().min(1).max(4096).optional(),
    error: z.string().min(1).max(256).optional(),
});
const GmailSearchSchema = z.object({
    q: z.string().trim().min(1).max(500),
});
export function createGmailRouter(dependencies) {
    const router = Router();
    const authenticate = requireAuthentication(dependencies.verifier);
    router.get('/gmail/status', authenticate, async (request, response, next) => {
        try {
            if (!dependencies.service) {
                response.json({ configured: false, connected: false, email: null });
                return;
            }
            const email = await dependencies.service.getConnectedEmail(request.auth.subject);
            response.json({ configured: true, connected: email !== null, email });
        }
        catch (error) {
            next(error);
        }
    });
    router.get('/gmail/connect', authenticate, async (request, response, next) => {
        try {
            if (!dependencies.service)
                throw gmailNotConfigured();
            const authorizationUrl = await dependencies.service.createAuthorizationUrl(request.auth.subject);
            response.json({ authorizationUrl });
        }
        catch (error) {
            next(error);
        }
    });
    router.get('/gmail/callback', async (request, response, next) => {
        try {
            if (!dependencies.service)
                throw gmailNotConfigured();
            const callback = CallbackQuerySchema.parse(request.query);
            if (callback.error) {
                await dependencies.service.consumeAuthorizationState(callback.state);
                response.status(200).type('html').send(callbackPage(false));
                return;
            }
            if (!callback.code) {
                throw new ApiError(400, 'invalid_gmail_callback', 'Google did not return an authorization code.');
            }
            await dependencies.service.completeAuthorization(callback.state, callback.code);
            response.status(200).type('html').send(callbackPage(true));
        }
        catch (error) {
            next(error);
        }
    });
    router.get('/gmail/messages', authenticate, async (request, response, next) => {
        try {
            if (!dependencies.service)
                throw gmailNotConfigured();
            const { q } = GmailSearchSchema.parse(request.query);
            const result = await dependencies.service.searchMessages(request.auth.subject, q);
            response.json(result);
        }
        catch (error) {
            next(error);
        }
    });
    router.delete('/gmail/connection', authenticate, async (request, response, next) => {
        try {
            if (!dependencies.service)
                throw gmailNotConfigured();
            await dependencies.service.disconnect(request.auth.subject);
            response.status(204).end();
        }
        catch (error) {
            next(error);
        }
    });
    return router;
}
function gmailNotConfigured() {
    return new ApiError(503, 'gmail_not_configured', 'Configure Google OAuth and the Gmail token encryption key to enable Gmail.');
}
function callbackPage(connected) {
    const title = connected ? 'Gmail connected' : 'Gmail connection cancelled';
    const detail = connected
        ? 'Read-only Gmail access is ready. You can close this window and return to Mana AI.'
        : 'No Gmail access was granted. You can close this window and return to Mana AI.';
    return `<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${title}</title><body><main><h1>${title}</h1><p>${detail}</p></main></body></html>`;
}
//# sourceMappingURL=routes.js.map