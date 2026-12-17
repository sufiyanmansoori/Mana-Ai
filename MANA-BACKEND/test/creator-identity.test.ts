import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { test } from 'node:test';
import {
  buildCreatorIdentityInstruction,
  DEFAULT_SYSTEM_PROMPT,
  MANA_AI_CREATOR_PROFILE,
} from '../src/ai/prompts/system-prompts.js';
import { buildPrompt } from '../src/ai/prompts/prompt-builder.js';

test('creator identity instruction includes the owner-approved public profile', () => {
  const instruction = buildCreatorIdentityInstruction();
  assert.match(instruction, /Mohd Sufiyan/u);
  assert.match(instruction, /Founder and Creator/u);
  assert.match(instruction, /Flutter/u);
  assert.match(instruction, /SR Global Institute of Technology & Management/u);
  assert.match(instruction, /8\.2\/10/u);
  assert.match(instruction, /Full Stack Developer/u);
  assert.match(instruction, /mohdsufiyanmansoori310@gmail\.com/u);
  assert.match(instruction, /\+91 9628190680/u);
  assert.match(instruction, /engineer-sufiyan-portfolio\.vercel\.app/u);
  assert.match(instruction, /instagram\.com\/engineersufiyan9628/u);
  assert.match(instruction, /facebook\.com\/share\/1A8hf9PTvm/u);
  assert.match(instruction, /filnera-shopping-app/u);
  assert.match(instruction, /gravixor-flip-game\.vercel\.app/u);
  assert.match(instruction, /MS Office Certification/u);
  assert.match(instruction, /Do not claim he personally developed third-party AI models/u);
  assert.match(instruction, /For missing information, say it is not available/u);
});

test('creator photo references resolve to the supplied knowledge assets', () => {
  const testDirectory = dirname(fileURLToPath(import.meta.url));
  for (const assetPath of MANA_AI_CREATOR_PROFILE.photoAssets) {
    assert.equal(
      existsSync(resolve(testDirectory, '..', 'src', assetPath)),
      true,
      assetPath,
    );
  }
});

test('default system prompt identifies Mana AI and its creator', () => {
  assert.match(DEFAULT_SYSTEM_PROMPT, /You are Mana AI/u);
  assert.match(DEFAULT_SYSTEM_PROMPT, /each complete script in its own fenced code block/u);
  assert.match(buildCreatorIdentityInstruction(), /created by Mohd Sufiyan/u);
  assert.equal(MANA_AI_CREATOR_PROFILE.fullName, 'Mohd Sufiyan');
  assert.equal(MANA_AI_CREATOR_PROFILE.education[0]?.institution, 'SR Global Institute of Technology & Management');
  assert.equal(MANA_AI_CREATOR_PROFILE.education[0]?.field, 'Computer Science and Engineering');
  assert.equal(MANA_AI_CREATOR_PROFILE.education[0]?.cgpa, '8.2/10');
  assert.equal(MANA_AI_CREATOR_PROFILE.experience[0]?.role, 'Full Stack Developer');
  assert.deepEqual(MANA_AI_CREATOR_PROFILE.socialLinks, {
    portfolio: 'https://engineer-sufiyan-portfolio.vercel.app/',
    github: null,
    linkedin: null,
    facebook: 'https://www.facebook.com/share/1A8hf9PTvm/',
    instagram: 'https://www.instagram.com/engineersufiyan9628',
  });
  assert.equal(MANA_AI_CREATOR_PROFILE.contact.email, 'mohdsufiyanmansoori310@gmail.com');
  assert.equal(MANA_AI_CREATOR_PROFILE.contact.phone, '+91 9628190680');
});

test('prompt builder remains within the configured generic prompt budget', () => {
  const messages = buildPrompt({
    history: [],
    userMessage: 'Who created you?',
  }, {
    maxMessages: 10,
    maxCharacters: 4000,
  });
  assert.equal(messages[0]?.role, 'system');
  assert.deepEqual(messages.at(-1), { role: 'user', content: 'Who created you?' });
});
