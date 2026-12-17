import { LibraryWording } from "../wording.ts";
import {
  ImportFailure,
  type PlainTextDocumentAst,
  assertPlainTextDocumentAst,
} from "../parsers/document-ast.ts";
import { parseDocxToAst } from "../parsers/docx-parser.ts";
import { parseEpubToAst } from "../parsers/epub-parser.ts";
import { parsePdfToAst } from "../parsers/pdf-parser.ts";
import { parsePastedToAst, parseTxtToAst } from "../parsers/text-parser.ts";
import { parseHtmlToAst } from "../parsers/web-page-parser.ts";

export class WorkerPolicyViolationError extends Error {
  override readonly name = "WorkerPolicyViolationError";
  readonly capability: string;

  constructor(capability: string) {
    super(`Blocked capability inside isolated document worker: ${capability}`);
    this.capability = capability;
  }
}

function blockedCallable(name: string): (...args: unknown[]) => never {
  return function blockedWorkerCapability(): never {
    throw new WorkerPolicyViolationError(name);
  };
}

function blockedTrapProxy(name: string): object {
  const fn = blockedCallable(name);
  return new Proxy(fn, {
    get(_target, prop) {
      if (prop === Symbol.toPrimitive || prop === "toString" || prop === "valueOf") {
        return () => `[Blocked:${name}]`;
      }
      throw new WorkerPolicyViolationError(`${name}.${String(prop)}`);
    },
    set(_target, prop) {
      throw new WorkerPolicyViolationError(`${name}.${String(prop)}`);
    },
    apply() {
      throw new WorkerPolicyViolationError(name);
    },
    construct() {
      throw new WorkerPolicyViolationError(name);
    },
  });
}

function defineBlocked(scope: object, key: string, value: unknown): void {
  const desc = Object.getOwnPropertyDescriptor(scope, key);
  if (desc !== undefined && desc.configurable === false) {
    if (desc.writable) {
      try {
        Reflect.set(scope, key, value);
      } catch {
        // Non-writable/non-configurable host property; cannot overwrite directly.
      }
    }
    return;
  }
  try {
    Object.defineProperty(scope, key, {
      configurable: false,
      enumerable: false,
      get() {
        throw new WorkerPolicyViolationError(key);
      },
      set() {
        throw new WorkerPolicyViolationError(key);
      },
    });
  } catch {
    try {
      Reflect.set(scope, key, value);
    } catch {
      // Ignore if host locks global property.
    }
  }
}

const BLOCKED_CALLABLES = [
  "fetch",
  "XMLHttpRequest",
  "WebSocket",
  "EventSource",
  "importScripts",
  "BroadcastChannel",
  "Worker",
  "SharedWorker",
  "open",
] as const;

const BLOCKED_OBJECTS = [
  "caches",
  "indexedDB",
  "Capacitor",
  "webkit",
  "Android",
] as const;

function scopeTargetsFor(root: object): object[] {
  const targets: object[] = [];
  const seen = new Set<object>();
  let current: object | null = root;
  while (
    current !== null &&
    current !== Object.prototype &&
    current !== Function.prototype &&
    !seen.has(current)
  ) {
    seen.add(current);
    targets.push(current);
    current = Object.getPrototypeOf(current) as object | null;
  }
  return targets;
}

function blockAcrossChain(
  targets: readonly object[],
  key: string,
  createValue: () => unknown,
): void {
  for (const target of targets) {
    const desc = Object.getOwnPropertyDescriptor(target, key);
    if (desc === undefined && !Object.isExtensible(target)) {
      continue;
    }
    defineBlocked(target, key, createValue());
  }
}

export function installRestrictiveWorkerPolicy(scope: object): void {
  const scopeTargets = scopeTargetsFor(scope);
  for (const name of BLOCKED_CALLABLES) {
    blockAcrossChain(scopeTargets, name, () => blockedTrapProxy(name));
  }
  for (const name of BLOCKED_OBJECTS) {
    blockAcrossChain(scopeTargets, name, () => blockedTrapProxy(name));
  }
  let nav: unknown;
  try {
    nav = Reflect.get(scope, "navigator");
  } catch {
    nav = null;
  }
  if (nav !== null && typeof nav === "object") {
    const navTargets = scopeTargetsFor(nav);
    blockAcrossChain(navTargets, "sendBeacon", () =>
      blockedCallable("navigator.sendBeacon"),
    );
  }
}

export type DocumentParseRequest =
  | {
      readonly kind: "txt";
      readonly fileName: string;
      readonly bytes: Uint8Array;
    }
  | {
      readonly kind: "pasted";
      readonly rawText: string;
      readonly title?: string | null | undefined;
    }
  | {
      readonly kind: "epub";
      readonly fileName: string;
      readonly bytes: Uint8Array;
    }
  | {
      readonly kind: "docx";
      readonly fileName: string;
      readonly bytes: Uint8Array;
    }
  | {
      readonly kind: "pdf";
      readonly fileName: string;
      readonly bytes: Uint8Array;
      readonly scannedText?: Readonly<Record<number, string>> | undefined;
      readonly allowAllScanned?: boolean | undefined;
    }
  | {
      readonly kind: "html";
      readonly url: string;
      readonly contentType: string | null;
      readonly bytes: Uint8Array;
    };

export type DocumentWorkerOutboundMessage =
  | {
      readonly type: "progress";
      readonly done: number;
      readonly total: number;
    }
  | {
      readonly type: "result";
      readonly ast: PlainTextDocumentAst;
    }
  | {
      readonly type: "error";
      readonly reason: string;
      readonly locked: boolean;
    };

export function parseDocumentRequest(
  request: DocumentParseRequest,
  onProgress?: (done: number, total: number) => void,
): PlainTextDocumentAst {
  let ast: PlainTextDocumentAst;
  if (request.kind === "txt") {
    ast = parseTxtToAst({ name: request.fileName, bytes: request.bytes });
  } else if (request.kind === "pasted") {
    ast = parsePastedToAst(request.rawText, request.title);
  } else if (request.kind === "epub") {
    ast = parseEpubToAst({
      fileName: request.fileName,
      bytes: request.bytes,
      onPageProgress: onProgress,
    });
  } else if (request.kind === "docx") {
    ast = parseDocxToAst({
      fileName: request.fileName,
      bytes: request.bytes,
    });
  } else if (request.kind === "pdf") {
    ast = parsePdfToAst({
      fileName: request.fileName,
      bytes: request.bytes,
      scannedText: request.scannedText,
      allowAllScanned: request.allowAllScanned,
      onPageProgress: onProgress,
    });
  } else {
    ast = parseHtmlToAst({
      bytes: request.bytes,
      contentType: request.contentType,
      url: request.url,
    });
  }
  return assertPlainTextDocumentAst(ast);
}

export function errorPayloadFor(
  err: unknown,
  fallbackReason: string = LibraryWording.errorCouldNotOpen,
): { readonly type: "error"; readonly reason: string; readonly locked: boolean } {
  if (err instanceof ImportFailure) {
    return { type: "error", reason: err.reason, locked: err.locked };
  }
  if (err instanceof WorkerPolicyViolationError) {
    return { type: "error", reason: fallbackReason, locked: false };
  }
  return { type: "error", reason: fallbackReason, locked: false };
}
