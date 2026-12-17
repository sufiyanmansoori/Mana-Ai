import { Router } from 'express';
import type { AppConfig } from '../../config.js';
import type { TokenVerifier } from '../../auth/tokens.js';
import { ChatRepository } from '../../chat/repository.js';
import type { ChatCompletionProvider } from '../../chat/provider.js';
import { type WebSearchProvider } from './web-search-tool.js';
export interface AiToolsRouteDependencies {
    config: AppConfig;
    verifier: TokenVerifier;
    repository: ChatRepository;
    completionProvider: ChatCompletionProvider;
    searchProvider?: WebSearchProvider;
}
export declare function createAiToolsRouter(dependencies: AiToolsRouteDependencies): Router;
