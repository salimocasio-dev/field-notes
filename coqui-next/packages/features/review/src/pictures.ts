/// <reference types="vite/client" />

/** The bundled content path. The native or web host may supply another asset root at build time. */
export function wordPictureUrl(path: string): string {
  const configured: unknown = import.meta.env['VITE_COQUI_REVIEW_ASSET_BASE'];
  const base = typeof configured === 'string' && configured.trim() ? configured : './historia/libros/';
  return new URL(path, new URL(base.endsWith('/') ? base : `${base}/`, document.baseURI)).href;
}

export function loadWordPictures(
  paths: readonly string[], urlFor: (path: string) => string, signal: AbortSignal,
): Promise<boolean> {
  return Promise.all(paths.map((path) => new Promise<boolean>((resolve) => {
    if (signal.aborted) {
      resolve(false);
      return;
    }
    const image = new Image();
    const finish = (ok: boolean) => {
      clearTimeout(timeout);
      image.onload = null;
      image.onerror = null;
      signal.removeEventListener('abort', cancel);
      if (!ok) image.removeAttribute('src');
      resolve(ok);
    };
    const cancel = () => { finish(false); };
    const timeout = setTimeout(cancel, 7_500);
    signal.addEventListener('abort', cancel, { once: true });
    image.onload = () => {
      void (typeof image.decode === 'function' ? image.decode() : Promise.resolve())
        .then(() => { finish(true); }, cancel);
    };
    image.onerror = cancel;
    image.src = urlFor(path);
  }))).then((ready) => ready.every(Boolean));
}
