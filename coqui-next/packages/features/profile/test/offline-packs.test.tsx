import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import {
  OfflinePacksSheet,
  type OfflinePackInfo,
  type OfflinePackManager,
} from "../src/index.ts";
import { createTestServices, Emitter } from "./fixtures.ts";

describe("OfflinePacksSheet", () => {
  it("renders default bundled starter pack (18.5 MB, 775 files, non-removable)", () => {
    const { services } = createTestServices();
    render(<OfflinePacksSheet open services={services} onClose={() => undefined} />);

    expect(screen.getByTestId("offline-packs-total")).toHaveTextContent(
      "Offline storage on device: 18 MB",
    );
    const starter = screen.getByTestId("offline-pack-starter-es");
    expect(starter).toHaveTextContent("Spanish starter pack");
    expect(starter).toHaveTextContent("Included offline");
    expect(starter).toHaveTextContent("18 MB · 775 files");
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
      "Offline storage on device: 24 MB",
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
});
