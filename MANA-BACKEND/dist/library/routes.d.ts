import { Router } from 'express';
import type { AppConfig } from '../config.js';
import type { TokenVerifier } from '../auth/tokens.js';
import { ChatRepository } from '../chat/repository.js';
import type { ObjectStorage } from '../storage/object-storage.js';
import type { IntegrationsRuntimeConfig } from '../config/integrations.js';
import { LibraryRepository } from './repository.js';
export declare function createLibraryRouter(dependencies: {
    config: AppConfig;
    verifier: TokenVerifier;
    chatRepository: ChatRepository;
    libraryRepository: LibraryRepository;
    storage: ObjectStorage;
    storageConfig: IntegrationsRuntimeConfig['storage'];
}): Router;
