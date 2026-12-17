import { cp } from 'node:fs/promises';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const backendDirectory = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const source = resolve(backendDirectory, 'src/ai/knowledge/creator/photos');
const destination = resolve(backendDirectory, 'dist/ai/knowledge/creator/photos');

await cp(source, destination, { recursive: true });
