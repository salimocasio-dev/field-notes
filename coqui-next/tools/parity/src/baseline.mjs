import { resolve, sep } from "node:path";
import { pathToFileURL } from "node:url";

export const baseline = "330a65b0c90b77f86a3a235dc95c5155fbd0ab05";
// Keep the trailing separator so relative URLs resolve inside the repo directory.
export const repo = pathToFileURL(resolve(import.meta.dirname, "../../../..") + sep);
export const seed = 1577;
export const timeZone = "America/New_York";
