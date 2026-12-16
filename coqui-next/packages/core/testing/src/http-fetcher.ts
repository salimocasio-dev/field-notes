type HttpOutcome = { readonly response: Response } | { readonly error: unknown };

function requestKey(request: Request): string {
  return `${request.method} ${request.url}`;
}

export class FakeHttpFetcher {
  readonly requests: Request[] = [];
  private readonly queues = new Map<string, HttpOutcome[]>();

  queueResponse(url: string | URL, response: Response, method = "GET"): void {
    this.enqueue(url, method, { response });
  }

  queueError(url: string | URL, error: unknown, method = "GET"): void {
    this.enqueue(url, method, { error });
  }

  readonly fetch: typeof fetch = (input, init) =>
    new Promise((resolve) => {
      const request = new Request(input, init);
      this.requests.push(request);
      request.signal.throwIfAborted();

      const key = requestKey(request);
      const queue = this.queues.get(key);
      const outcome = queue?.shift();
      if (queue?.length === 0) this.queues.delete(key);
      if (outcome === undefined) throw new Error(`Unscripted request: ${key}`);
      if ("error" in outcome) throw outcome.error;
      resolve(outcome.response);
    });

  private enqueue(url: string | URL, method: string, outcome: HttpOutcome): void {
    const key = requestKey(new Request(url, { method }));
    const queue = this.queues.get(key) ?? [];
    queue.push(outcome);
    this.queues.set(key, queue);
  }
}
