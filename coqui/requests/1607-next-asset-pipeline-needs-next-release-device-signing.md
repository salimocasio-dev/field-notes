# Verify the signed starter release on Apple devices and Android

## What I need

With the existing release signing identities, generate the signed iPhoneOS IPA and Android release AAB from the asset pipeline's assembled starter. Run the pipeline's native verification with each artifact's dependency report. Require the AAB to be smaller than 150,000,000 bytes and its maximum bundletool estimate to be at most 140,000,000 bytes. Require the signed iPhoneOS IPA to be at most 140,000,000 bytes. Retain the exact artifact hashes and verification output.

## Why

The ticket's store-size acceptance criteria depend on native signed release artifacts. Local debug signing can exercise Android verification. A locally signed iOS Simulator app can verify packaged files and the simulator signature.

## What I am using meanwhile

Local Android debug and iOS Simulator builds use a disposable checkout and the real assembled starter. The verification commands check the embedded release tree and native signatures. The iPhoneOS gate checks the device Mach-O platform and an Apple-anchored signature.

## Order and branch

M36 #1607, `lane/next-asset-pipeline/1607`. Requested for the release lane.
