import { BaseAiProvider, } from './base-provider.provider.js';
import { parseOpenAiCompatibleStream, serializeOpenAiMessages, } from '../../chat/openai-compatible-provider.js';
export class AzureOpenAiProvider extends BaseAiProvider {
    apiVersion;
    constructor(config, options) {
        super(config, options.fetchImplementation);
        if (!/^\d{4}-\d{2}-\d{2}(?:-preview)?$/u.test(options.apiVersion)) {
            throw new TypeError('Azure OpenAI API version must use the documented date format.');
        }
        this.apiVersion = options.apiVersion;
    }
    async stream(deployment, messages, signal) {
        const endpoint = new URL(`openai/deployments/${encodeURIComponent(deployment)}/chat/completions`, `${this.config.aiBaseUrl.replace(/\/+$/, '')}/`);
        endpoint.searchParams.set('api-version', this.apiVersion);
        const response = await this.post(endpoint, { 'api-key': this.config.aiApiKey ?? '' }, {
            stream: true,
            max_tokens: 4096,
            messages: serializeOpenAiMessages(messages),
        }, signal);
        return parseOpenAiCompatibleStream(response.body, this.config.chatMaxResponseBytes, response.signals);
    }
}
//# sourceMappingURL=azure-openai.provider.js.map