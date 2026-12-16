import { StrictMode, useState } from "react";
import type { ReactNode } from "react";
import { createRoot } from "react-dom/client";
import {
  NocheCaption,
  NocheIcon,
  NocheIconButton,
  NocheMapDisc,
  NocheMic,
  NocheNextButton,
  NocheOutlineButton,
  NochePill,
  NocheRoot,
  NocheScreen,
  NocheSheet,
  NocheTag,
  NocheTextButton,
  nocheMicStates,
  typeClass,
} from "../../src/index.ts";
import type { NocheTagGrow, NocheTagKind } from "../../src/index.ts";
import "../../src/tokens/fonts.css";
import "../../src/tokens/tokens.css";
import "../../src/tokens/base.css";
import "./gallery.css";
import { arabicSample, galleryIcons, spanishSample } from "./samples.ts";
import type { Sample } from "./samples.ts";

const params = new URLSearchParams(window.location.search);
const startDirection = params.get("dir") === "rtl" ? "rtl" : "ltr";
const startOpen = params.get("open");
const nothing = (): void => undefined;

function Specimen({ title, children }: { readonly title: string; readonly children: ReactNode }) {
  return (
    <NocheScreen as="section" className="gallery__specimen">
      <h2 className={`${typeClass("label")} gallery__title`}>{title}</h2>
      <div className="gallery__body">{children}</div>
    </NocheScreen>
  );
}

const tagKinds: readonly NocheTagKind[] = ["rest", "named", "next", "here", "locked"];
const grows: readonly NocheTagGrow[] = ["start", "end", "center"];

function Tags({ sample }: { readonly sample: Sample }) {
  return (
    <>
      {grows.map((grow) => (
        <div className="gallery__row" key={grow}>
          {tagKinds.map((kind) => (
            <NocheTag key={kind} kind={kind} grow={grow} icon="map" name={sample.place} course={sample.course} onPress={nothing} />
          ))}
        </div>
      ))}
    </>
  );
}

function Controls({ sample }: { readonly sample: Sample }) {
  const [picked, setPicked] = useState(true);
  return (
    <>
      <div className="gallery__row">
        <NocheNextButton label={sample.button} course={sample.course} onPress={nothing} />
        <NocheNextButton label={sample.button} course={sample.course} small onPress={nothing} />
        <NocheNextButton label="Disabled" />
      </div>
      <div className="gallery__row">
        <NocheTextButton label="Skip" onPress={nothing} />
        <NocheOutlineButton label="Again" onPress={nothing} />
        <NocheIconButton icon="back" label="Back" onPress={nothing} />
        <NocheIconButton icon="speaker" label="Listen" onPress={nothing} />
      </div>
      <div className="gallery__row">
        <NochePill label={sample.pill} course={sample.course} onPress={nothing} />
        <NochePill
          label={sample.pill}
          course={sample.course}
          selected={picked}
          onPress={() => {
            setPicked(!picked);
          }}
        />
        <NochePill label={sample.pill} course={sample.course} locked />
      </div>
    </>
  );
}

function Mic({ sample }: { readonly sample: Sample }) {
  return (
    <>
      {nocheMicStates.map((state) => (
        <NocheMic key={state} state={state} words={sample.mic} course={sample.course} level={0.6} onPress={nothing} />
      ))}
    </>
  );
}

function Captions({ sample }: { readonly sample: Sample }) {
  return (
    <>
      <NocheCaption course={sample.course} words={sample.caption} defaultOpenIndex={startOpen === "popover" ? 1 : undefined} onReplayWord={nothing} />
      <NocheCaption course={sample.course} words={sample.twelve} size="prompt" />
      <NocheCaption course={sample.course} words={sample.long} size="body" />
    </>
  );
}

function Composed({ sample }: { readonly sample: Sample }) {
  return (
    <>
      <div className="gallery__row">
        <NocheIconButton icon="back" label="Back" onPress={nothing} />
        <NocheTag kind="next" icon="map" name={sample.place} course={sample.course} onPress={nothing} />
        <NocheTag kind="locked" name={sample.other} course={sample.course} />
      </div>
      <NocheCaption course={sample.course} words={sample.caption} size="line" />
      <NocheMic state="ready" words={sample.mic} course={sample.course} onPress={nothing} />
      <div className="gallery__map">
        <NocheMapDisc label="Map" current onPress={nothing} />
      </div>
    </>
  );
}

function Gallery() {
  const [dir, setDir] = useState<"ltr" | "rtl">(startDirection);
  const [sheet, setSheet] = useState(startOpen === "sheet");
  const sample = dir === "rtl" ? arabicSample : spanishSample;
  const close = (): void => {
    setSheet(false);
  };
  return (
    <NocheRoot dir={dir}>
      <div className="gallery">
        <NocheScreen as="section" className="gallery__bar">
          <NochePill
            label="ltr Spanish"
            selected={dir === "ltr"}
            onPress={() => {
              setDir("ltr");
            }}
          />
          <NochePill
            label="rtl Arabic"
            selected={dir === "rtl"}
            onPress={() => {
              setDir("rtl");
            }}
          />
        </NocheScreen>
        <Specimen title="Composed screen">
          <Composed sample={sample} />
        </Specimen>
        <Specimen title="Tags by grow: rest, named, next, here, locked">
          <Tags sample={sample} />
        </Specimen>
        <Specimen title="Buttons and pills">
          <Controls sample={sample} />
        </Specimen>
        <Specimen title="Mic, six states">
          <Mic sample={sample} />
        </Specimen>
        <Specimen title="Caption, three sizes">
          <Captions sample={sample} />
        </Specimen>
        <Specimen title="Sheet">
          <NocheOutlineButton
            label="Open sheet"
            onPress={() => {
              setSheet(true);
            }}
          />
        </Specimen>
        <Specimen title="Icons">
          <div className="gallery__icons">
            {galleryIcons.map((icon) => (
              <NocheIcon key={icon} icon={icon} size={24} />
            ))}
          </div>
        </Specimen>
        <NocheSheet open={sheet} title="Sheet" onClose={close}>
          <NocheCaption course={sample.course} words={sample.caption} />
          <NocheNextButton label={sample.button} course={sample.course} onPress={close} />
        </NocheSheet>
      </div>
    </NocheRoot>
  );
}

const mount = document.getElementById("app");
if (mount) {
  createRoot(mount).render(
    <StrictMode>
      <Gallery />
    </StrictMode>,
  );
}
