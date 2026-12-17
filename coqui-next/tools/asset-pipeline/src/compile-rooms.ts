import { mkdirSync, readFileSync, rmSync } from "node:fs";
import { parseArgs } from "node:util";
import { expect, outsideRepo, write } from "./io.ts";
import { compileRooms } from "./room-compiler.ts";
import type { RoomSource } from "./room-compiler.ts";

function readSource(filename: string): RoomSource {
  return { filename, bytes: readFileSync(filename) };
}

async function run(): Promise<void> {
  const { values, positionals } = parseArgs({
    allowPositionals: true,
    options: { dest: { type: "string" }, catalog: { type: "string" } },
  });
  expect(values.dest && positionals.length > 0,
    "Usage: compile:rooms --dest <new external directory> [--catalog <json>] <room.json or room.glb>...");
  const destination = outsideRepo(values.dest);
  const result = await compileRooms(positionals.map(readSource),
    values.catalog === undefined ? undefined : readSource(values.catalog));
  mkdirSync(destination);
  try {
    for (const [path, bytes] of result) write(destination, path, bytes);
  } catch (error) {
    rmSync(destination, { recursive: true, force: true });
    throw error;
  }
  console.log(`Compiled ${String(positionals.length)} ${positionals.length === 1 ? "room" : "rooms"} to ${destination}`);
}

try {
  await run();
} catch (error) {
  process.exitCode = 1;
  for (let cause: unknown = error; cause !== undefined;) {
    console.error(cause instanceof Error ? cause.message : cause);
    cause = cause instanceof Error ? cause.cause : undefined;
  }
}
