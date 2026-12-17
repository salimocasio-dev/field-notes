import {
  ImportFailure,
  type PlainTextDocumentAst,
  assertPlainTextDocumentAst,
} from "../parsers/document-ast.ts";
import { LibraryWording } from "../wording.ts";
import {
  type DocumentParseRequest,
  type DocumentWorkerOutboundMessage,
  parseDocumentRequest,
} from "./worker-policy.ts";

export const DEFAULT_WORKER_PARSE_TIMEOUT_MS = 30_000;

export interface DocumentParseOptions {
  readonly onProgress?: ((done: number, total: number) => void) | undefined;
  readonly signal?: AbortSignal | undefined;
}

export interface DocumentImportWorkerClient {
  parse(
    request: DocumentParseRequest,
    options?: DocumentParseOptions,
  ): Promise<PlainTextDocumentAst>;
}

function cloneRequestForWorker(request: DocumentParseRequest): {
  readonly payload: DocumentParseRequest;
  readonly transfer: Transferable[];
} {
  if (request.kind === "pasted") {
    return { payload: request, transfer: [] };
  }
  const copied = new Uint8Array(request.bytes.length);
  copied.set(request.bytes);
  return {
    payload: { ...request, bytes: copied },
    transfer: [copied.buffer],
  };
}

export function createWebWorkerDocumentParser(
  config: { readonly timeoutMs?: number | undefined } = {},
): DocumentImportWorkerClient {
  const timeoutMs = config.timeoutMs ?? DEFAULT_WORKER_PARSE_TIMEOUT_MS;

  return {
    parse(
      request: DocumentParseRequest,
      options: DocumentParseOptions = {},
    ): Promise<PlainTextDocumentAst> {
      return new Promise<PlainTextDocumentAst>((resolve, reject) => {
        if (options.signal?.aborted === true) {
          reject(new ImportFailure(LibraryWording.errorCouldNotOpen));
          return;
        }

        let worker: Worker;
        try {
          worker = new Worker(
            new URL("./document-import.worker.ts", import.meta.url),
            { type: "module", credentials: "omit" },
          );
        } catch {
          reject(new ImportFailure(LibraryWording.errorCouldNotOpen));
          return;
        }

        let settled = false;
        let timerId: ReturnType<typeof setTimeout> | null = null;

        const cleanup = (): void => {
          if (timerId !== null) {
            clearTimeout(timerId);
            timerId = null;
          }
          options.signal?.removeEventListener("abort", onAbort);
          worker.terminate();
        };

        const fail = (err: unknown): void => {
          if (settled) return;
          settled = true;
          cleanup();
          reject(err instanceof Error ? err : new ImportFailure(LibraryWording.errorCouldNotOpen));
        };

        const onAbort = (): void => {
          fail(new ImportFailure(LibraryWording.errorCouldNotOpen));
        };

        options.signal?.addEventListener("abort", onAbort, { once: true });

        if (timeoutMs > 0) {
          timerId = setTimeout(() => {
            fail(new ImportFailure(LibraryWording.errorCouldNotOpen));
          }, timeoutMs);
        }

        worker.onmessage = (event: MessageEvent<DocumentWorkerOutboundMessage>): void => {
          const msg = event.data;
          if (msg.type === "progress") {
            options.onProgress?.(msg.done, msg.total);
            return;
          }
          if (msg.type === "error") {
            fail(new ImportFailure(msg.reason, msg.locked));
            return;
          }
          try {
            const validated = assertPlainTextDocumentAst(msg.ast);
            if (settled) return;
            settled = true;
            cleanup();
            resolve(validated);
          } catch {
            fail(new ImportFailure(LibraryWording.errorCouldNotOpen));
          }
        };

        worker.onerror = (): void => {
          fail(new ImportFailure(LibraryWording.errorCouldNotOpen));
        };
        worker.onmessageerror = (): void => {
          fail(new ImportFailure(LibraryWording.errorCouldNotOpen));
        };

        const { payload, transfer } = cloneRequestForWorker(request);
        worker.postMessage(payload, transfer);
      });
    },
  };
}

export function createInProcessIsolatedDocumentParser(): DocumentImportWorkerClient {
  return {
    async parse(
      request: DocumentParseRequest,
      options: DocumentParseOptions = {},
    ): Promise<PlainTextDocumentAst> {
      if (options.signal?.aborted === true) {
        throw new ImportFailure(LibraryWording.errorCouldNotOpen);
      }
      await Promise.resolve();
      const { payload } = cloneRequestForWorker(request);
      const ast = parseDocumentRequest(payload, options.onProgress);
      return assertPlainTextDocumentAst(ast);
    },
  };
}

export class WorkerUnavailableError extends ImportFailure {
  override readonly name: string = "WorkerUnavailableError";

  constructor(reason: string = LibraryWording.errorCouldNotOpen) {
    super(reason, false);
  }
}

export function createDefaultDocumentParser(): DocumentImportWorkerClient {
  const workerClient = createWebWorkerDocumentParser();
  return {
    parse(
      request: DocumentParseRequest,
      options?: DocumentParseOptions,
    ): Promise<PlainTextDocumentAst> {
      if (typeof Worker !== "function") {
        return Promise.reject(new WorkerUnavailableError());
      }
      return workerClient.parse(request, options);
    },
  };
}
