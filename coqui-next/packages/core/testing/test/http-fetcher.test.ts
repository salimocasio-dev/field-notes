import { expect, it } from "vitest";
import { createFakeHost } from "@coqui/testing";

it("uses the bound fetch with Requests, URL objects, method overrides and FIFO scripts", async () => {
  const { httpFetcher } = createFakeHost();
  const url = new URL("https://coqui.invalid/content");
  const fetchResource: typeof fetch = httpFetcher.fetch;
  const error = new Error("scripted offline failure");

  httpFetcher.queueResponse(url, new Response("one", { status: 201 }), "post");
  httpFetcher.queueError(url, error, "POST");
  httpFetcher.queueResponse(url, new Response("two"), "POST");
  httpFetcher.queueResponse(url, new Response("read", { status: 404 }));
  const request = new Request(url, { headers: { "X-Caller": "test" } });

  const first = await fetchResource(request, { method: "POST", body: "payload" });
  expect(first.status).toBe(201);
  await expect(first.text()).resolves.toBe("one");
  await expect(fetchResource(url, { method: "POST" })).rejects.toBe(error);
  const read = await fetchResource(url.href);
  expect(read.status).toBe(404);
  await expect(read.text()).resolves.toBe("read");
  await expect((await fetchResource(url, { method: "POST" })).text()).resolves.toBe("two");

  const logged = httpFetcher.requests[0];
  expect(logged?.headers.get("X-Caller")).toBe("test");
  await expect(logged?.text()).resolves.toBe("payload");
  expect(httpFetcher.requests.map(({ method, url }) => [method, url])).toEqual([
    ["POST", url.href], ["POST", url.href], ["GET", url.href], ["POST", url.href],
  ]);
});

it("fails closed on unscripted URLs and methods and preserves scripts on pre-abort", async () => {
  const { httpFetcher } = createFakeHost();
  const url = "https://coqui.invalid/only";
  const other = "https://coqui.invalid/other";
  httpFetcher.queueResponse(url, new Response("written"), "PUT");

  await expect(httpFetcher.fetch(other)).rejects.toThrow(`Unscripted request: GET ${other}`);
  await expect(httpFetcher.fetch(url)).rejects.toThrow(`Unscripted request: GET ${url}`);

  const reason = new Error("aborted by test");
  await expect(httpFetcher.fetch(url, { method: "PUT", signal: AbortSignal.abort(reason) }))
    .rejects.toBe(reason);
  await expect((await httpFetcher.fetch(url, { method: "PUT" })).text()).resolves.toBe("written");
  await expect(httpFetcher.fetch(url, { method: "PUT" })).rejects.toThrow(
    `Unscripted request: PUT ${url}`,
  );
});
