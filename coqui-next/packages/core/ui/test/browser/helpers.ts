// Shared by the tests that run the probe page in a real Chrome.
import { existsSync, readFileSync, statSync } from "node:fs";
import { createServer } from "node:http";
import type { Server } from "node:http";
import path from "node:path";
import { build } from "vite";

const packageRoot = path.resolve(import.meta.dirname, "../..");

export const onCi = process.env["CI"] !== undefined && process.env["CI"] !== "";

export function findChrome(): string | undefined {
  const candidates = [process.env["CHROME_PATH"], "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", "/usr/bin/google-chrome", "/usr/bin/google-chrome-stable", "/usr/bin/chromium", "/usr/bin/chromium-browser"];
  return candidates.find((candidate): candidate is string => candidate !== undefined && candidate !== "" && existsSync(candidate));
}

/** Builds a probe page (`index.html` unless another is named) into `<dir>/site` and returns that folder. */
export async function buildProbe(dir: string, entry = "index.html"): Promise<string> {
  const site = path.join(dir, "site");
  await build({
    root: path.join(packageRoot, "test/browser/probe"),
    base: "./",
    logLevel: "silent",
    configFile: false,
    build: { outDir: site, emptyOutDir: true, rolldownOptions: { input: path.join(packageRoot, "test/browser/probe", entry) } },
  });
  return site;
}

/** Serves the built site on a free local port. A POST is handed to `onPost` and answered 204. */
export async function serveSite(site: string, onPost: (body: string) => void = () => undefined): Promise<{ server: Server; port: number }> {
  const server = createServer((request, response) => {
    if (request.method === "POST") {
      let body = "";
      request.on("data", (chunk: Buffer) => { body += chunk.toString(); });
      request.on("end", () => {
        response.writeHead(204).end();
        onPost(body);
      });
      return;
    }
    const name = decodeURIComponent((request.url ?? "/").split("?")[0] ?? "/");
    const file = path.join(site, name === "/" ? "index.html" : name);
    if (!file.startsWith(site) || !existsSync(file) || !statSync(file).isFile()) {
      response.writeHead(404).end();
      return;
    }
    const type = file.endsWith(".html") ? "text/html" : file.endsWith(".js") ? "text/javascript" : file.endsWith(".css") ? "text/css" : file.endsWith(".ttf") ? "font/ttf" : "application/octet-stream";
    response.writeHead(200, { "content-type": type }).end(readFileSync(file));
  });
  await new Promise<void>((done) => server.listen(0, "127.0.0.1", done));
  const address = server.address();
  return { server, port: typeof address === "object" && address ? address.port : 0 };
}
