import type { WorldManifestInput } from '@coqui/contracts';
import { InkList, Story } from 'inkjs';
import type { InkWorldHost, ValidatedInkJson } from './types';
import { bindInkWorld, createInkWorld } from './world';

export function createInkStory(
  json: ValidatedInkJson,
  binding?: { readonly manifest: WorldManifestInput; readonly host: InkWorldHost },
): Story {
  const story = new Story(json);
  if (binding) {
    bindInkWorld(story, InkList, createInkWorld(binding.manifest), binding.host);
  } else {
    story.allowExternalFunctionFallbacks = true;
  }
  return story;
}
