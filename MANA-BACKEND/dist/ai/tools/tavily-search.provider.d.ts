import type { WebSearchProvider, WebSearchResult } from './web-search-tool.js';
export declare class TavilySearchProvider implements WebSearchProvider {
    private readonly apiKey;
    private readonly baseUrl;
    private readonly fetchImplementation;
    constructor(apiKey: string, baseUrl?: string, fetchImplementation?: typeof fetch);
    search(query: string, signal: AbortSignal): Promise<readonly WebSearchResult[]>;
}
