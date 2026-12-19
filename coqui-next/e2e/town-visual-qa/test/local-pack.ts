import { loadFixture } from './fixture.ts';

export const fixture = await loadFixture(async (path) => {
  const response = await fetch(`/qa-content/${path}`);
  if (!response.ok || response.headers.has('X-QA-Missing-Content')) throw new Error(`Cannot read ${path} (HTTP ${String(response.status)})`);
  return response.text();
});
const inventoryResponse = await fetch('/qa-model-index');
if (!inventoryResponse.ok) throw new Error('Cannot read local model inventory');
export const modelIds = new Set(await inventoryResponse.json() as string[]);
