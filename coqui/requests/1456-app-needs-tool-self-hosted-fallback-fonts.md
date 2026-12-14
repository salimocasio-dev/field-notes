# The site build lets the app self-host CanvasKit's fallback fonts

## What I need

`coqui/tool/build_sitio.sh` (and `check_sitio.mjs`) to allow the bootstrap to start the loader with
`config.fontFallbackBaseUrl` pointing at self-hosted Noto fallback fonts (still no service worker settings), so the app
can drop `https://fonts.gstatic.com` from `connect-src`.

## Why

#1456: zero CSP font errors. Text with a glyph no bundled font covers (emoji, symbols) makes CanvasKit `fetch` Noto
fonts from `fontFallbackBaseUrl`, which is `https://fonts.gstatic.com/s/` unless the loader is told otherwise.

## What I am using meanwhile

The CSP allows `https://fonts.gstatic.com` in `connect-src` only.

## Order and branch

#1456, `lane/app/1456`.
