import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import {
  DEFAULT_STARTER_PACK,
  offlinePacksEmptyBody,
  offlinePacksEmptyTitle,
  OfflinePacksSheet,
  type OfflinePackInfo,
  type OfflinePackManager,
} from "../src/index.ts";
import { createTestServices, Emitter } from "./fixtures.ts";

const THIS_DIR = path.dirname(fileURLToPath(import.meta.url));
const STARTER_MANIFEST_PATH = path.resolve(
  THIS_DIR,
  "../../../../assets/manifests/starter-assets.json",
);

describe("OfflinePacksSheet", () => {
  it("matches starter-assets.json compressedBytes and entries parity", () => {
    const manifest = JSON.parse(fs.readFileSync(STARTER_MANIFEST_PATH, "utf8")) as {
      readonly starter: {
        readonly entries: number;
        readonly measured: { readonly compressedBytes: number };
      };
    };

    expect(DEFAULT_STARTER_PACK.sizeBytes).toBe(manifest.starter.measured.compressedBytes);
    expect(DEFAULT_STARTER_PACK.entryCount).toBe(manifest.starter.entries);
  });

  it("renders default bundled starter pack (18 MB archive, 775 files, non-removable)", () => {
    const { services } = createTestServices();
    render(<OfflinePacksSheet open services={services} onClose={() => undefined} />);

    expect(screen.getByTestId("offline-packs-total")).toHaveTextContent(
      "Offline pack archive size: 18 MB",
    );
    const starter = screen.getByTestId("offline-pack-starter-es");
    expect(starter).toHaveTextContent("Spanish starter pack");
    expect(starter).toHaveTextContent("Included offline archive");
    expect(starter).toHaveTextContent("Archive size: 18 MB · 775 files");
    expect(screen.queryByRole("button", { name: "Remove" })).not.toBeInTheDocument();
  });

  it("supports download, verify, two-step remove confirmation, and reactive updates", async () => {
    const { services } = createTestServices();
    const emitter = new Emitter<void>();

    let packs: OfflinePackInfo[] = [
      {
        id: "starter-es",
        name: "Spanish starter pack",
        description: "Core bundle",
        sizeBytes: 18_462_859,
        status: "bundled",
        removable: false,
      },
      {
        id: "fr-town",
        name: "French town pack",
        description: "Paris street & bakery audio",
        languageCode: "fr",
        sizeBytes: 5_400_000,
        status: "available",
        removable: true,
      },
    ];

    const removeMock = vi.fn((packId: string) => {
      packs = packs.map((p) => (p.id === packId ? { ...p, status: "available" } : p));
      emitter.emit(undefined);
      return Promise.resolve();
    });

    const manager: OfflinePackManager = {
      get packs() {
        return packs;
      },
      changes: emitter,
      install: vi.fn((packId: string) => {
        packs = packs.map((p) => (p.id === packId ? { ...p, status: "installed" } : p));
        emitter.emit(undefined);
        return Promise.resolve();
      }),
      verify: vi.fn((packId: string) => Promise.resolve(packId === "fr-town")),
      remove: removeMock,
    };

    render(
      <OfflinePacksSheet open services={services} manager={manager} onClose={() => undefined} />,
    );

    const frCard = screen.getByTestId("offline-pack-fr-town");
    expect(frCard).toHaveTextContent("Not downloaded");
    expect(frCard).toHaveTextContent("5.4 MB");

    // Download
    fireEvent.click(screen.getByRole("button", { name: "Download" }));
    await waitFor(() => {
      expect(screen.getByTestId("offline-pack-fr-town")).toHaveTextContent("Installed");
    });
    expect(screen.getByTestId("offline-packs-total")).toHaveTextContent(
      "Offline pack archive size: 24 MB",
    );

    // Verify
    const verifyButtons = screen.getAllByRole("button", { name: "Verify" });
    const frVerifyBtn = verifyButtons[1];
    expect(frVerifyBtn).toBeDefined();
    if (frVerifyBtn !== undefined) {
      fireEvent.click(frVerifyBtn);
    }
    expect(await screen.findByTestId("offline-pack-verified-fr-town")).toHaveTextContent(
      "Verified",
    );

    // Two-step remove: first click asks confirmation, does not remove yet
    fireEvent.click(screen.getByRole("button", { name: "Remove" }));
    expect(removeMock).not.toHaveBeenCalled();
    expect(screen.getByRole("button", { name: "Confirm remove" })).toBeInTheDocument();

    fireEvent.click(screen.getByRole("button", { name: "Confirm remove" }));
    await waitFor(() => {
      expect(screen.getByTestId("offline-pack-fr-town")).toHaveTextContent("Not downloaded");
    });
    expect(removeMock).toHaveBeenCalledWith("fr-town");
  });

  it("clears Verified badge and shows error when a subsequent verify rejects or returns false", async () => {
    const { services } = createTestServices();
    const verifyMock = vi
      .fn<(packId: string) => Promise<boolean>>()
      .mockResolvedValueOnce(true)
      .mockRejectedValueOnce(new Error("checksum mismatch"))
      .mockResolvedValueOnce(false);

    const packs: OfflinePackInfo[] = [
      {
        id: "fr-town",
        name: "French town pack",
        description: "Paris street & bakery audio",
        sizeBytes: 5_400_000,
        status: "installed",
        removable: true,
      },
      {
        id: "ar-town",
        name: "Arabic town pack",
        description: "Cairo market audio",
        sizeBytes: 6_200_000,
        status: "installed",
        removable: true,
        verified: true,
      },
    ];

    const manager: OfflinePackManager = {
      packs,
      verify: verifyMock,
    };

    render(
      <OfflinePacksSheet open services={services} manager={manager} onClose={() => undefined} />,
    );

    const verifyButtons = screen.getAllByRole("button", { name: "Verify" });
    const frVerifyBtn = verifyButtons[0];
    const arVerifyBtn = verifyButtons[1];
    expect(frVerifyBtn).toBeDefined();
    expect(arVerifyBtn).toBeDefined();

    // Case 1: fr-town verifies true, then next verify rejects -> Verified cleared + error shown
    if (frVerifyBtn !== undefined) fireEvent.click(frVerifyBtn);
    expect(await screen.findByTestId("offline-pack-verified-fr-town")).toHaveTextContent(
      "Verified",
    );

    if (frVerifyBtn !== undefined) fireEvent.click(frVerifyBtn);
    await waitFor(() => {
      expect(screen.queryByTestId("offline-pack-verified-fr-town")).not.toBeInTheDocument();
    });
    expect(screen.getByTestId("offline-pack-fr-town")).toHaveTextContent(
      "Pack check found a problem.",
    );

    // Case 2: ar-town starts with manager-supplied verified: true, then verify returns false -> Verified cleared + error shown
    expect(screen.getByTestId("offline-pack-verified-ar-town")).toHaveTextContent("Verified");
    if (arVerifyBtn !== undefined) fireEvent.click(arVerifyBtn);
    await waitFor(() => {
      expect(screen.queryByTestId("offline-pack-verified-ar-town")).not.toBeInTheDocument();
    });
    expect(screen.getByTestId("offline-pack-ar-town")).toHaveTextContent(
      "Pack check found a problem.",
    );
  });

  it("renders empty state and hides total when manager supplies an empty packs array", () => {
    const { services } = createTestServices();
    const manager: OfflinePackManager = { packs: [] };

    render(
      <OfflinePacksSheet open services={services} manager={manager} onClose={() => undefined} />,
    );

    const empty = screen.getByTestId("offline-packs-empty");
    expect(empty).toHaveTextContent(offlinePacksEmptyTitle);
    expect(empty).toHaveTextContent(offlinePacksEmptyBody);
    expect(screen.queryByTestId("offline-packs-total")).not.toBeInTheDocument();
    expect(screen.queryByTestId(`offline-pack-${DEFAULT_STARTER_PACK.id}`)).not.toBeInTheDocument();
  });
});
