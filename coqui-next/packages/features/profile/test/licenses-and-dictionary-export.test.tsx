import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { type Entitlements, type Plan } from "@coqui/contracts";
import { fireEvent, render, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import {
  AboutSheet,
  BUNDLED_SPDX_NOTICES,
  exportDictionaryBundle,
  SPDX_DOCUMENT_META,
  VERBATIM_DICTIONARY_NOTICE_MD,
  type DictionaryExportSource,
  type DictionaryFileSaver,
  type ExportedTextFile,
} from "../src/index.ts";
import { createTestServices, Emitter } from "./fixtures.ts";

const THIS_DIR = path.dirname(fileURLToPath(import.meta.url));
const ASSETS_DIR = path.resolve(THIS_DIR, "../../../../assets");

interface RawSpdxDocument {
  readonly spdxVersion: string;
  readonly packages: readonly {
    readonly SPDXID: string;
    readonly name: string;
    readonly versionInfo?: string;
    readonly licenseConcluded: string;
  }[];
}

describe("SPDX licenses & dictionary export", () => {
  it("bundles all 17 SPDX packages and byte-identical verbatim notice files from coqui-next/assets", () => {
    const spdxRaw = JSON.parse(
      fs.readFileSync(path.join(ASSETS_DIR, "manifests/licenses.spdx.json"), "utf8"),
    ) as RawSpdxDocument;

    expect(SPDX_DOCUMENT_META.spdxVersion).toBe(spdxRaw.spdxVersion);
    expect(BUNDLED_SPDX_NOTICES).toHaveLength(spdxRaw.packages.length);
    expect(BUNDLED_SPDX_NOTICES).toHaveLength(17);

    const byId = new Map(BUNDLED_SPDX_NOTICES.map((entry) => [entry.spdxId, entry]));
    const coveredNoticeFiles = new Set<string>();

    for (const pkg of spdxRaw.packages) {
      const entry = byId.get(pkg.SPDXID);
      expect(entry).toBeDefined();
      expect(entry?.name).toBe(pkg.name);
      expect(entry?.version).toBe(pkg.versionInfo);
      expect(entry?.license).toBe(pkg.licenseConcluded);
      for (const file of entry?.noticeFiles ?? []) {
        coveredNoticeFiles.add(file.fileName);
        const diskText = fs.readFileSync(path.join(ASSETS_DIR, "notices", file.fileName), "utf8");
        expect(file.text).toBe(diskText);
      }
    }

    const diskNoticeFiles = fs
      .readdirSync(path.join(ASSETS_DIR, "notices"))
      .filter((name) => name !== "README.md" && !name.startsWith("."));

    expect([...coveredNoticeFiles].sort()).toEqual(diskNoticeFiles.sort());
    expect(VERBATIM_DICTIONARY_NOTICE_MD).toBe(
      fs.readFileSync(path.join(ASSETS_DIR, "notices/dictionary-NOTICE.md"), "utf8"),
    );
  });

  it("renders Yo -> About -> Licenses completely offline with all 17 entries and expandable notice texts", () => {
    const { services } = createTestServices();

    render(<AboutSheet open services={services} onClose={() => undefined} />);

    expect(screen.getByTestId("about-contact")).toBeInTheDocument();
    expect(screen.getByTestId("about-privacy")).toBeInTheDocument();
    expect(screen.getByTestId("about-dictionary-credit")).toHaveTextContent("CC BY-SA 4.0");

    fireEvent.click(screen.getByTestId("about-licenses-row"));
    expect(screen.getByTestId("licenses-view")).toBeInTheDocument();
    expect(screen.getByTestId("licenses-summary")).toHaveTextContent(
      "17 bundled and build components (SPDX-2.3).",
    );

    for (const entry of BUNDLED_SPDX_NOTICES) {
      expect(screen.getByTestId(`license-entry-${entry.id}`)).toBeInTheDocument();
      for (const file of entry.noticeFiles) {
        expect(
          screen.getByTestId(`license-notice-text-${entry.id}-${file.fileName}`),
        ).toBeInTheDocument();
      }
    }

    fireEvent.click(screen.getByRole("button", { name: "Back" }));
    expect(screen.getByTestId("about-sheet")).toBeInTheDocument();
  });

  it("exports verbatim es-en.tsv and NOTICE.md without restrictions across every Plan", async () => {
    const verbatimTsv =
      "# Coqui offline dictionary\n# License: CC-BY-SA-4.0\nhola\thello\tinterjection\ncanción\tsong\tnoun\n";
    const verbatimNotice = VERBATIM_DICTIONARY_NOTICE_MD;

    for (const plan of ["free", "course", "courseAndCalls"] as readonly Plan[]) {
      const savedFiles: ExportedTextFile[] = [];
      const entitlements: Entitlements = {
        plan,
        has: () => false,
        changes: new Emitter<void>(),
        priceOf: () => null,
        callMinutes: () => null,
        buy: vi.fn(),
        restore: vi.fn(),
      };
      const { services } = createTestServices({ entitlements });
      const dictionaryExport: DictionaryExportSource = {
        readTsv: () => Promise.resolve(verbatimTsv),
        readNotice: () => Promise.resolve(verbatimNotice),
      };
      const dictionaryFileSaver: DictionaryFileSaver = {
        save: (file) => {
          savedFiles.push(file);
          return Promise.resolve(`Files/${file.fileName}`);
        },
      };

      const { unmount } = render(
        <AboutSheet
          open
          services={services}
          extras={{ dictionaryExport, dictionaryFileSaver }}
          onClose={() => undefined}
        />,
      );

      fireEvent.click(screen.getByRole("button", { name: "Export dictionary" }));
      expect(await screen.findByTestId("dictionary-export-status")).toHaveTextContent(
        "Exported es-en.tsv and NOTICE.md (Files/es-en.tsv, Files/NOTICE.md).",
      );

      expect(savedFiles).toEqual([
        {
          fileName: "es-en.tsv",
          mimeType: "text/tab-separated-values;charset=utf-8",
          text: verbatimTsv,
        },
        {
          fileName: "NOTICE.md",
          mimeType: "text/markdown;charset=utf-8",
          text: verbatimNotice,
        },
      ]);
      unmount();
    }

    // Web Blob fallback saves both files untouched too
    const blobFiles: ExportedTextFile[] = [];
    const result = await exportDictionaryBundle({
      source: {
        readTsv: () => Promise.resolve(verbatimTsv),
        readNotice: () => Promise.resolve(verbatimNotice),
      },
      fallbackWebDownload: (file) => {
        blobFiles.push(file);
        return file.fileName;
      },
    });
    expect(result.exported).toBe(true);
    expect(blobFiles.map((f) => f.text)).toEqual([verbatimTsv, verbatimNotice]);
  });
});
