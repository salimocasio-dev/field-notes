// external_url.dart: ExternalUrlOpener (Dart takes a Uri)
/** Opens a link outside the app; resolves false when it could not. Never rejects. */
export type ExternalUrlOpener = (url: string) => Promise<boolean>;
