# Coquí YouTube Caption Proxy (Personal Use)

A tiny, zero-cost (Cloudflare Workers Free tier) helper that fetches YouTube's caption track for any pasted YouTube link or unbundled video and returns clean WebVTT to `YouTubeCaptionTranscriptProvider` in `feature_video`.

## Deploy (3 steps)

1. From this folder, deploy to your Cloudflare account:
   ```bash
   npx wrangler deploy
   ```
2. Optional (recommended): lock CORS to your own origins:
   ```bash
   npx wrangler secret put ALLOWED_ORIGINS
   # e.g. https://<your-domain>,http://localhost:8080
   ```
3. Build or run Coquí with the deployed URL and personal-use transcripts enabled:
   ```bash
   flutter build web --no-web-resources-cdn \
     --dart-define=COQUI_PERSONAL_TRANSCRIPTS=true \
     --dart-define=COQUI_CAPTION_PROXY_URL=https://coqui-caption-proxy.<your-subdomain>.workers.dev
   ```

## Kill switch

Omit `COQUI_PERSONAL_TRANSCRIPTS` (or pass `--dart-define=COQUI_PERSONAL_TRANSCRIPTS=false`, the default) to turn off both `personalUsePendingPermission` bundled transcripts and live caption fetching in public builds. You can also set `kEnableAutoTranscripts = false` in `lib/src/transcripts/auto_transcript.dart` or omit `COQUI_CAPTION_PROXY_URL` at build time to disable live caption fetching everywhere while keeping allowed bundled playlist transcripts and manual `.srt`/`.vtt` imports working.
