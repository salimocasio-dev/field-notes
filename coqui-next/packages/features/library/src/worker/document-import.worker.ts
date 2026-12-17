import {
  type DocumentParseRequest,
  type DocumentWorkerOutboundMessage,
  errorPayloadFor,
  installRestrictiveWorkerPolicy,
  parseDocumentRequest,
} from "./worker-policy.ts";

// Harden the worker global scope immediately before registering any handlers.
installRestrictiveWorkerPolicy(globalThis);

interface WorkerGlobalLike {
  onmessage: ((event: MessageEvent<DocumentParseRequest>) => void) | null;
  postMessage(message: DocumentWorkerOutboundMessage): void;
}

const workerScope = globalThis as unknown as WorkerGlobalLike;

workerScope.onmessage = (event: MessageEvent<DocumentParseRequest>): void => {
  try {
    const ast = parseDocumentRequest(event.data, (done, total) => {
      workerScope.postMessage({ type: "progress", done, total });
    });
    workerScope.postMessage({ type: "result", ast });
  } catch (err: unknown) {
    workerScope.postMessage(errorPayloadFor(err));
  }
};
