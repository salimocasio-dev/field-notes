# Request: On-device page reading, web page fetching and the Share inbox in `coqui_platform`

## What I need

Implementations of the seams in `coqui/packages/core/coqui_contracts/lib/src/import_sources.dart` (their request was fulfilled and pruned in `#799`). All cost nothing and run on the device.

1. `ScannedPageReader`:
   - iOS: render each page with PDFKit and read it with Vision `VNRecognizeTextRequest` (accurate recognition, language from the course).
   - Android: render with `android.graphics.pdf.PdfRenderer` and read with ML Kit Text Recognition (the bundled Latin model, on the device). The plugin is chosen per Part 1.8 and added to the allowlist by the orchestrator first.
   - Web: none.
   - One string per asked page, in order, a blank line between text blocks, `''` for a page with no text; `onPage` after each page; any failure throws.
2. `WebPageFetcher`:
   - Phones: `dart:io` `HttpClient`: GET, at most 5 redirects, a 20 s timeout, a 20 MB cap, and a generic User-Agent that names no person.
   - Web: `fetch` through `package:web`. A network-level `TypeError` becomes `WebPageBlockedException`.
   - `FetchedWebPage.url` is the address after redirects; an HTTP error status throws.
   - On phones and on the web, the fetcher enforces the 20 MB cap while the body streams in: it stops reading as soon as the body passes the cap and throws. It never buffers the whole body and checks its size afterwards.
3. `ShareInbox`: phones only. The plugin is chosen per Part 1.8 (candidates: `receive_sharing_intent`, `share_handler`). It takes text, URLs and files (PDF, EPUB, .docx, TXT).

## Why

Order #117 (N5.6): scanned PDFs, web pages and Share from another app on phones, at no cost.

## What I am using meanwhile

The local types in `feature_library/lib/src/import_sources.dart`, the test fakes in `feature_library/test/import_fakes.dart`, and the screen's notes: scanned PDFs and web pages say what is not available (on the web, to use the phone app), and no Share line is shown.

## Order and branch

- Order: #117
- Branch: `lane/feature_library/117`
