## What I need

`coqui_content` reads `libros/story_thumbs/index.json` (format: `{"v": 1, "lugares": [{"id", "hero", "muestra", "cuentos": [{"id", "img", "muestra"}]}]}`, written by `content/story_thumbs/draw.js`) and hands each story's `img` and each place's `hero` to the map (through whatever course metadata the contracts owner chooses), so #376 can put them on the story tiles and the place hero. Preview stories (places 4 to 10) have entries too; their pictures are served from `libros/` like the others.

## Why

Story #379 (a drawn thumbnail per story and a hero per place), and #376.

## What I am using meanwhile

Nothing reads the index yet; the map keeps its Repaso crops / plain boxes until #376.

## Order and branch

#379, `lane/content/379`.
