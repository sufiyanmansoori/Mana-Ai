import { z } from 'zod';
import { ApiError } from '../../errors.js';
const TavilyResponseSchema = z.object({
    results: z.array(z.object({
        title: z.string().default(''),
        url: z.string().url(),
        content: z.string().default(''),
    })),
});
export class TavilySearchProvider {
    apiKey;
    baseUrl;
    fetchImplementation;
    constructor(apiKey, baseUrl = 'https://api.tavily.com', fetchImplementation = fetch) {
        this.apiKey = apiKey;
        this.baseUrl = baseUrl;
        this.fetchImplementation = fetchImplementation;
    }
    async search(query, signal) {
        const timeout = AbortSignal.timeout(12_000);
        let response;
        try {
            response = await this.fetchImplementation(new URL('/search', this.baseUrl), {
                method: 'POST',
                headers: { 'content-type': 'application/json' },
                body: JSON.stringify({
                    api_key: this.apiKey,
                    query,
                    search_depth: 'basic',
                    max_results: 8,
                    include_answer: false,
                }),
                signal: AbortSignal.any([signal, timeout]),
            });
        }
        catch (error) {
            if (signal.aborted)
                throw signal.reason ?? error;
            if (timeout.aborted) {
                throw new ApiError(504, 'web_search_timeout', 'Web search took too long. Please try again.');
            }
            throw new ApiError(502, 'web_search_unavailable', 'The web search provider could not be reached.');
        }
        if (!response.ok) {
            await response.body?.cancel();
            if (response.status === 429) {
                throw new ApiError(503, 'web_search_busy', 'The web search provider is busy. Please retry shortly.');
            }
            throw new ApiError(502, 'web_search_failed', 'The web search provider could not complete this request.');
        }
        let payload;
        try {
            payload = await response.json();
        }
        catch {
            throw new ApiError(502, 'invalid_web_search_response', 'The web search provider returned an invalid response.');
        }
        const parsed = TavilyResponseSchema.safeParse(payload);
        if (!parsed.success) {
            throw new ApiError(502, 'invalid_web_search_response', 'The web search provider returned an invalid response.');
        }
        return parsed.data.results.map((result) => ({
            title: result.title,
            url: result.url,
            snippet: result.content,
        }));
    }
}
//# sourceMappingURL=tavily-search.provider.js.map