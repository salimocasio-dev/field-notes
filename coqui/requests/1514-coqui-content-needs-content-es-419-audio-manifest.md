# Declare the audio override in the Spanish Town verifier

## What I need

In `content/town/es/verify_with_loader.dart`, add
`"files":{"audioManifest":"audio_manifest.json"}` to the synthetic
`content/town/es-419/manifest.json` alongside `"extends":"es"`.
Keep the existing clip and voice assertions. Run
`python3 content/town/es/test_es_pack.py -k test_dart_loader_verifier`.

## Why

Story #1514 requires every layer to declare its optional files. The verifier
supplies an audio override without declaring it, so the overlay inherits the
base pack's `tap_orange` and fails the voice and clip assertion. The declaration
works with both versions of the loader.

## What I am using meanwhile

The package tests declare the overlay audio file. A temporary copy of the
Spanish verifier with just the declaration added passed against the new loader.

## Order and branch

Order #1514, branch `lane/coqui_content/1514`. The verifier belongs to `lane:content`.
