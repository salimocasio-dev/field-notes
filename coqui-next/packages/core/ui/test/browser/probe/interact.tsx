// Pieces that need real key and pointer input: a mixed segmented group and the tab bar between two buttons.
import { useState } from "react";
import { createRoot } from "react-dom/client";
import { NocheRoot, NocheScreen, NocheSegmented, NocheTabBar } from "../../../src/index.ts";
import type { NocheTabId } from "../../../src/index.ts";
import "../../../src/tokens/fonts.css";
import "../../../src/tokens/tokens.css";
import "../../../src/tokens/base.css";

const query = new URLSearchParams(window.location.search);
const dir = query.get("dir") === "rtl" ? "rtl" : "ltr";
const width = Number(query.get("width") ?? "0");
const compact = query.get("compact") === "1";
const names: Record<NocheTabId, string> = { library: "Library", words: "Words", map: "Map", speak: "Speak", me: "Me" };

function Segments() {
  const [value, setValue] = useState("a");
  return (
    <div style={width > 0 ? { inlineSize: width } : { padding: 16 }} data-value={value}>
      <NocheSegmented
        ariaLabel="Mixed"
        compact={compact}
        selected={value}
        onChange={setValue}
        options={[
          { value: "a", icon: "headphones", ariaLabel: "First" },
          { value: "b", icon: "chapters", label: "Listen" },
          { value: "c", icon: "lineSpacingLoose", ariaLabel: "Third" },
        ]}
      />
    </div>
  );
}

function Tabs() {
  const [tab, setTab] = useState<NocheTabId>("words");
  return (
    <>
      <button type="button" id="before">before</button>
      <NocheTabBar selected={tab} names={names} course={{ lang: "en" }} onSelect={setTab} />
      <button type="button" id="after">after</button>
    </>
  );
}

const mount = document.getElementById("app");
if (mount) {
  createRoot(mount).render(
    <NocheRoot dir={dir}>
      <NocheScreen>{query.get("mode") === "tabs" ? <Tabs /> : <Segments />}</NocheScreen>
    </NocheRoot>,
  );
}
