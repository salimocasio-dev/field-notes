# Make `ContentCatalog` implement `WordTableCatalog`

## What I need

`coqui_content`: add `WordTableCatalog` to the `implements` list of `ContentCatalog`. Its existing `wordTable` getter and `resolveWord(testedId, {storyPalabras})` already match the contract; add `@override` to each.

## Why

Request 59 asked for the course word table on the catalog contract. `coqui_contracts` now has `WordTableCatalog` and the `CourseWordTable` extension (#370), so callers holding a `CourseCatalog` can read `wordTable` and call `resolveWord` once the catalog implements it.

## What I am using meanwhile

`course.wordTable` is empty and `course.resolveWord` uses only `storyPalabras` for catalogs that do not implement `WordTableCatalog`.

## Order and branch

Order 370 · branch `contracts/370` (the contract); the `coqui_content` change goes on its own lane branch after this lands.
