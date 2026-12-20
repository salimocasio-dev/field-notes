import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { type BackupFileSaver, type Entitlements, type Plan } from "@coqui/contracts";
import { act, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import {
  aboutExportDictionarySuccess,
  AboutSheet,
  BUNDLED_SPDX_NOTICES,
  DICTIONARY_BLOB_REVOKE_AFTER_MS,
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

const VERBATIM_TSV =
  "# Coqui offline dictionary\n# License: CC-BY-SA-4.0\nhola\thello\tinterjection\ncanción\tsong\tnoun\n";

function makeEntitlementsForPlan(plan: Plan): Entitlements {
  return {
    plan,
    has: () => false,
    changes: new Emitter<void>(),
    priceOf: () => null,
    callMinutes: () => null,
    buy: vi.fn(),
    restore: vi.fn(),
  };
}

describe("SPDX licenses & dictionary export", () => {
  afterEach(() => {
    vi.useRealTimers();
    vi.restoreAllMocks();
  });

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
    for (const plan of ["free", "course", "courseAndCalls"] as readonly Plan[]) {
      const savedFiles: ExportedTextFile[] = [];
      const { services } = createTestServices({ entitlements: makeEntitlementsForPlan(plan) });
      const dictionaryExport: DictionaryExportSource = {
        readTsv: () => Promise.resolve(VERBATIM_TSV),
        readNotice: () => Promise.resolve(VERBATIM_DICTIONARY_NOTICE_MD),
      };
      const dictionaryFileSaver: DictionaryFileSaver = {
        save: (file) => {
          savedFiles.push(file);
          return Promise.resolve(`Files/${file.fileName}`);
        },
      };
      const backupSaveSpy = vi.fn(() => Promise.resolve("should-not-be-called"));
      const backupFileSaver: BackupFileSaver = { save: backupSaveSpy };

      const { unmount } = render(
        <AboutSheet
          open
          services={services}
          extras={{ dictionaryExport, dictionaryFileSaver, backupFileSaver }}
          onClose={() => undefined}
        />,
      );

      fireEvent.click(screen.getByRole("button", { name: "Export dictionary" }));
      expect(await screen.findByTestId("dictionary-export-status")).toHaveTextContent(
        "Exported es-en.tsv and NOTICE.md (Files/es-en.tsv, Files/NOTICE.md).",
      );

      expect(backupSaveSpy).not.toHaveBeenCalled();
      expect(savedFiles).toEqual([
        {
          fileName: "es-en.tsv",
          mimeType: "text/tab-separated-values;charset=utf-8",
          text: VERBATIM_TSV,
        },
        {
          fileName: "NOTICE.md",
          mimeType: "text/markdown;charset=utf-8",
          text: VERBATIM_DICTIONARY_NOTICE_MD,
        },
      ]);
      unmount();
    }
  });

  it("never calls backupFileSaver.save when dictionaryFileSaver is omitted on native hosts", async () => {
    const backupSaveSpy = vi.fn(() => Promise.resolve("Downloads/es-en.tsv.json"));
    const backupFileSaver: BackupFileSaver = { save: backupSaveSpy };
    const { services } = createTestServices({
      appInfo: { isWeb: false, isAndroid: true },
    });
    const dictionaryExport: DictionaryExportSource = {
      readTsv: () => Promise.resolve(VERBATIM_TSV),
      readNotice: () => Promise.resolve(VERBATIM_DICTIONARY_NOTICE_MD),
    };

    render(
      <AboutSheet
        open
        services={services}
        extras={{ dictionaryExport, backupFileSaver }}
        onClose={() => undefined}
      />,
    );

    fireEvent.click(screen.getByRole("button", { name: "Export dictionary" }));
    expect(await screen.findByTestId("dictionary-export-error")).toHaveTextContent(
      "Exporting the dictionary is not available on this device yet.",
    );
    expect(backupSaveSpy).not.toHaveBeenCalled();

    const bundleResult = await exportDictionaryBundle({
      source: dictionaryExport,
      isWeb: false,
    });
    expect(bundleResult.status).toBe("unavailable");
  });

  it("preserves partial state when NOTICE.md is cancelled and completes on Save NOTICE.md", async () => {
    const savedFiles: ExportedTextFile[] = [];
    const { services } = createTestServices();
    const dictionaryExport: DictionaryExportSource = {
      readTsv: () => Promise.resolve(VERBATIM_TSV),
      readNotice: () => Promise.resolve(VERBATIM_DICTIONARY_NOTICE_MD),
    };
    const saveMock = vi
      .fn<(file: ExportedTextFile) => Promise<string | null>>()
      .mockImplementationOnce((file) => {
        savedFiles.push(file);
        return Promise.resolve("Files/es-en.tsv");
      })
      .mockResolvedValueOnce(null)
      .mockImplementationOnce((file) => {
        savedFiles.push(file);
        return Promise.resolve("Files/NOTICE.md");
      });

    render(
      <AboutSheet
        open
        services={services}
        extras={{ dictionaryExport, dictionaryFileSaver: { save: saveMock } }}
        onClose={() => undefined}
      />,
    );

    fireEvent.click(screen.getByRole("button", { name: "Export dictionary" }));
    const status = await screen.findByTestId("dictionary-export-status");
    expect(status).toHaveTextContent("es-en.tsv");
    expect(status).toHaveTextContent("NOTICE.md");
    expect(screen.queryByTestId("dictionary-export-error")).not.toBeInTheDocument();

    const retryButton = screen.getByRole("button", { name: "Save NOTICE.md" });
    fireEvent.click(retryButton);

    await waitFor(() => {
      expect(screen.getByTestId("dictionary-export-status")).toHaveTextContent(
        "Exported es-en.tsv and NOTICE.md (Files/es-en.tsv, Files/NOTICE.md).",
      );
    });
    expect(screen.queryByRole("button", { name: "Save NOTICE.md" })).not.toBeInTheDocument();
    expect(savedFiles.map((f) => f.text)).toEqual([VERBATIM_TSV, VERBATIM_DICTIONARY_NOTICE_MD]);
  });

  it("preserves partial state without 'Nothing was changed' when NOTICE.md throws and recovers on retry", async () => {
    const savedFiles: ExportedTextFile[] = [];
    const { services } = createTestServices();
    const dictionaryExport: DictionaryExportSource = {
      readTsv: () => Promise.resolve(VERBATIM_TSV),
      readNotice: () => Promise.resolve(VERBATIM_DICTIONARY_NOTICE_MD),
    };
    const saveMock = vi
      .fn<(file: ExportedTextFile) => Promise<string | null>>()
      .mockImplementationOnce((file) => {
        savedFiles.push(file);
        return Promise.resolve("Files/es-en.tsv");
      })
      .mockRejectedValueOnce(new Error("disk full"))
      .mockImplementationOnce((file) => {
        savedFiles.push(file);
        return Promise.resolve("Files/NOTICE.md");
      });

    render(
      <AboutSheet
        open
        services={services}
        extras={{ dictionaryExport, dictionaryFileSaver: { save: saveMock } }}
        onClose={() => undefined}
      />,
    );

    fireEvent.click(screen.getByRole("button", { name: "Export dictionary" }));
    const error = await screen.findByTestId("dictionary-export-error");
    expect(error).toHaveTextContent("NOTICE.md");
    expect(error.textContent).not.toContain("Nothing was changed");
    expect(screen.getByTestId("dictionary-export-status")).toHaveTextContent("es-en.tsv");

    fireEvent.click(screen.getByRole("button", { name: "Save NOTICE.md" }));
    await waitFor(() => {
      expect(screen.getByTestId("dictionary-export-status")).toHaveTextContent(
        "Exported es-en.tsv and NOTICE.md (Files/es-en.tsv, Files/NOTICE.md).",
      );
    });
    expect(screen.queryByTestId("dictionary-export-error")).not.toBeInTheDocument();
    expect(savedFiles.map((f) => f.text)).toEqual([VERBATIM_TSV, VERBATIM_DICTIONARY_NOTICE_MD]);
  });

  it("browser download fallback triggers one download per click, delays Blob URL revoke by 60s, and works across all plans", async () => {
    vi.useFakeTimers();

    for (const plan of ["free", "course", "courseAndCalls"] as readonly Plan[]) {
      const clickedDownloads: { fileName: string; href: string }[] = [];
      const createdBlobs: Blob[] = [];
      let urlCounter = 0;

      const createObjectURLSpy = vi.fn((blob: Blob) => {
        createdBlobs.push(blob);
        urlCounter += 1;
        return `blob:test-${String(urlCounter)}`;
      });
      const revokeObjectURLSpy = vi.fn();

      Object.defineProperty(window.URL, "createObjectURL", {
        configurable: true,
        writable: true,
        value: createObjectURLSpy,
      });
      Object.defineProperty(window.URL, "revokeObjectURL", {
        configurable: true,
        writable: true,
        value: revokeObjectURLSpy,
      });

      const clickSpy = vi
        .spyOn(HTMLAnchorElement.prototype, "click")
        .mockImplementation(function recordClick(this: HTMLAnchorElement) {
          clickedDownloads.push({ fileName: this.download, href: this.href });
        });

      const backupSaveSpy = vi.fn(() => Promise.resolve("should-not-be-called"));
      const { services } = createTestServices({ entitlements: makeEntitlementsForPlan(plan) });
      const dictionaryExport: DictionaryExportSource = {
        readTsv: () => Promise.resolve(VERBATIM_TSV),
        readNotice: () => Promise.resolve(VERBATIM_DICTIONARY_NOTICE_MD),
      };

      const { unmount } = render(
        <AboutSheet
          open
          services={services}
          extras={{ dictionaryExport, backupFileSaver: { save: backupSaveSpy } }}
          onClose={() => undefined}
        />,
      );

      fireEvent.click(screen.getByRole("button", { name: "Export dictionary" }));
      await act(async () => {
        await Promise.resolve();
        await Promise.resolve();
        await Promise.resolve();
      });
      expect(screen.getByTestId("dictionary-export-status")).toHaveTextContent(
        "Saved es-en.tsv to your downloads. Select Save NOTICE.md to download the license notice.",
      );

      // Only 1 download on first click, and object URL is NOT revoked synchronously
      expect(backupSaveSpy).not.toHaveBeenCalled();
      expect(clickedDownloads).toEqual([{ fileName: "es-en.tsv", href: "blob:test-1" }]);
      expect(revokeObjectURLSpy).not.toHaveBeenCalled();

      // Advance less than 60s -> still not revoked
      vi.advanceTimersByTime(DICTIONARY_BLOB_REVOKE_AFTER_MS - 1);
      expect(revokeObjectURLSpy).not.toHaveBeenCalled();

      // Second click downloads NOTICE.md verbatim
      fireEvent.click(screen.getByRole("button", { name: "Save NOTICE.md" }));
      await act(async () => {
        await Promise.resolve();
        await Promise.resolve();
      });
      expect(screen.getByTestId("dictionary-export-status")).toHaveTextContent(
        "Exported es-en.tsv and NOTICE.md (your downloads).",
      );
      expect(clickedDownloads).toEqual([
        { fileName: "es-en.tsv", href: "blob:test-1" },
        { fileName: "NOTICE.md", href: "blob:test-2" },
      ]);
      expect(await createdBlobs[0]?.text()).toBe(VERBATIM_TSV);
      expect(await createdBlobs[1]?.text()).toBe(VERBATIM_DICTIONARY_NOTICE_MD);

      // 1ms more revokes the first URL (at 60,000ms); 60,000ms revokes the second
      vi.advanceTimersByTime(1);
      expect(revokeObjectURLSpy).toHaveBeenCalledWith("blob:test-1");
      vi.advanceTimersByTime(DICTIONARY_BLOB_REVOKE_AFTER_MS);
      expect(revokeObjectURLSpy).toHaveBeenCalledWith("blob:test-2");

      clickSpy.mockRestore();
      unmount();
    }
  });

  it("aboutExportDictionarySuccess deduplicates trimmed non-empty places preserving first-seen order", () => {
    expect(aboutExportDictionarySuccess([])).toBe("Exported es-en.tsv and NOTICE.md.");
    expect(aboutExportDictionarySuccess(["", "   "])).toBe("Exported es-en.tsv and NOTICE.md.");
    expect(aboutExportDictionarySuccess(["your downloads", "your downloads"])).toBe(
      "Exported es-en.tsv and NOTICE.md (your downloads).",
    );
    expect(
      aboutExportDictionarySuccess(["  Files/es-en.tsv ", "Files/es-en.tsv", "  ", "Files/NOTICE.md"]),
    ).toBe("Exported es-en.tsv and NOTICE.md (Files/es-en.tsv, Files/NOTICE.md).");
  });
});
