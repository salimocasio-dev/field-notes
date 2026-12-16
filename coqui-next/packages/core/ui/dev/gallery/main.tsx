import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import { Gallery } from "./gallery.tsx";

const params = new URLSearchParams(window.location.search);

const mount = document.getElementById("app");
if (mount) {
  createRoot(mount).render(
    <StrictMode>
      <Gallery startDirection={params.get("dir") === "rtl" ? "rtl" : "ltr"} startOpen={params.get("open")} />
    </StrictMode>,
  );
}
