import { ApiError } from '../../errors.js';
export function throwProviderStreamError(error, signals) {
    if (signals?.caller.aborted)
        throw signals.caller.reason ?? error;
    if (signals?.timeout.aborted) {
        throw new ApiError(504, 'ai_provider_timeout', 'The AI provider stream timed out.');
    }
    if (error instanceof ApiError)
        throw error;
    throw new ApiError(502, 'ai_provider_stream_disconnected', 'The AI provider interrupted the response stream.');
}
export class BaseAiProvider {
    config;
    fetchImplementation;
    constructor(config, fetchImplementation = fetch) {
        this.config = config;
        this.fetchImplementation = fetchImplementation;
    }
    async post(endpoint, headers, body, signal) {
        if (!this.config.aiApiKey) {
            throw new ApiError(503, 'ai_provider_not_configured', 'AI provider credentials have not been configured on the server.');
        }
        const timeout = AbortSignal.timeout(this.config.aiTimeoutMs);
        const requestSignal = AbortSignal.any([signal, timeout]);
        const requestBody = JSON.stringify(body);
        const maximumRetries = Math.max(0, Math.min(this.config.aiConfig?.maxRetries ?? 0, 5));
        for (let attempt = 0;; attempt += 1) {
            let response;
            try {
                response = await this.fetchImplementation(endpoint, {
                    method: 'POST',
                    headers: {
                        ...headers,
                        accept: 'text/event-stream',
                        'content-type': 'application/json',
                    },
                    body: requestBody,
                    signal: requestSignal,
                });
            }
            catch (error) {
                if (signal.aborted)
                    throw signal.reason ?? error;
                if (timeout.aborted) {
                    throw new ApiError(504, 'ai_provider_timeout', 'The AI provider did not respond in time.');
                }
                if (error instanceof TypeError && attempt < maximumRetries) {
                    await waitBeforeRetry(attempt, requestSignal);
                    continue;
                }
                throw new ApiError(502, 'ai_provider_unavailable', 'The AI provider could not be reached.');
            }
            if (!response.ok) {
                const retryableStatus = response.status === 429 ||
                    response.status === 502 ||
                    response.status === 503 ||
                    response.status === 504;
                const retryAfter = response.headers.get('retry-after');
                await response.body?.cancel();
                if (retryableStatus && attempt < maximumRetries) {
                    await waitBeforeRetry(attempt, requestSignal, retryAfter);
                    continue;
                }
                if (response.status === 429) {
                    throw new ApiError(503, 'ai_provider_busy', 'The AI provider is temporarily busy.');
                }
                throw new ApiError(502, 'ai_provider_error', 'The AI provider rejected the request.');
            }
            if (!response.headers.get('content-type')?.toLowerCase().startsWith('text/event-stream')) {
                await response.body?.cancel();
                throw new ApiError(502, 'invalid_ai_stream', 'The AI provider returned an unsupported response.');
            }
            if (!response.body) {
                throw new ApiError(502, 'empty_ai_stream', 'The AI provider returned an empty response.');
            }
            return { body: response.body, signals: { caller: signal, timeout } };
        }
    }
}
async function waitBeforeRetry(attempt, signal, retryAfter) {
    if (signal.aborted)
        throw signal.reason;
    const parsedSeconds = retryAfter === undefined || retryAfter === null
        ? Number.NaN
        : Number(retryAfter);
    const retryAfterMs = Number.isFinite(parsedSeconds)
        ? Math.max(0, Math.min(parsedSeconds * 1000, 1500))
        : 0;
    const delayMs = Math.max(retryAfterMs, Math.min(150 * (2 ** attempt), 1200));
    await new Promise((resolve, reject) => {
        const timer = setTimeout(() => {
            signal.removeEventListener('abort', onAbort);
            resolve();
        }, delayMs);
        const onAbort = () => {
            clearTimeout(timer);
            reject(signal.reason);
        };
        signal.addEventListener('abort', onAbort, { once: true });
    });
}
//# sourceMappingURL=base-provider.provider.js.map