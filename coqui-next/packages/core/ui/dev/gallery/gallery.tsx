import { useState } from "react";
import type { ReactNode } from "react";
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
  typeClass,
} from "../../src/index.ts";
import type { NocheMicState, NocheTagGrow, NocheTagKind } from "../../src/index.ts";
import "../../src/tokens/fonts.css";
import "../../src/tokens/tokens.css";
import "../../src/tokens/base.css";
import "./gallery.css";
import { Bars, Cards, Segments, Switches, Tabs } from "./pieces.tsx";
import { arabicSample, galleryIcons, spanishSample } from "./samples.ts";
import type { Sample } from "./samples.ts";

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

function TagRow({ sample, grow }: { readonly sample: Sample; readonly grow: NocheTagGrow }) {
  return (
    <div className="gallery__row">
      {tagKinds.map((kind) => (
        <NocheTag key={kind} kind={kind} grow={grow} icon="map" name={sample.place} course={sample.course} onPress={nothing} />
      ))}
    </div>
  );
}

function Controls({ sample }: { readonly sample: Sample }) {
  const [picked, setPicked] = useState(true);
  return (
    <div className="gallery__stack">
      <NocheTextButton label="Skip" onPress={nothing} />
      <NocheOutlineButton label="Again" onPress={nothing} />
      <NocheNextButton label="Disabled" />
      <div className="gallery__row">
        <NocheIconButton icon="back" label="Back" onPress={nothing} />
        <NocheIconButton icon="speaker" label="Listen" onPress={nothing} />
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
    </div>
  );
}

const micOrder: readonly NocheMicState[] = ["ready", "thinking", "right", "notYet", "listening", "theySpeak"];

function Mics({ sample }: { readonly sample: Sample }) {
  return (
    <div className="gallery__mics">
      {micOrder.map((state) => (
        <div key={state} className="gallery__mic" data-wide={state === "listening" || state === "theySpeak" ? "true" : "false"}>
          <NocheMic state={state} words={sample.mic} course={sample.course} level={0.6} onPress={nothing} />
        </div>
      ))}
    </div>
  );
}

function Captions({ sample, startOpen }: { readonly sample: Sample; readonly startOpen: string | null }) {
  return (
    <div className="gallery__stack">
      <NocheCaption course={sample.course} words={sample.caption} defaultOpenIndex={startOpen === "popover" ? 1 : undefined} onReplayWord={nothing} />
      <NocheCaption course={sample.course} words={sample.twelve} size="prompt" />
      <NocheCaption course={sample.course} words={sample.long} size="body" />
    </div>
  );
}

function Composed({ sample }: { readonly sample: Sample }) {
  return (
    <div className="gallery__composed">
      <div className="gallery__row">
        <NocheTag kind="here" icon="map" name={sample.place} course={sample.course} onPress={nothing} />
        <NocheTag kind="locked" name={sample.other} course={sample.course} />
      </div>
      <NocheCaption course={sample.course} words={sample.caption} size="line" />
      <div className="gallery__centre">
        <NocheMic state="ready" words={sample.mic} course={sample.course} onPress={nothing} />
      </div>
      <div className="gallery__centre gallery__foot">
        <NocheMapDisc label="Map" current onPress={nothing} />
      </div>
    </div>
  );
}

export interface GalleryProps {
  readonly startDirection?: "ltr" | "rtl";
  /** "sheet", "sheet-popover" or "popover": start with that open. */
  readonly startOpen?: string | null;
}

/** Every piece in every state, in the Noche look. */
export function Gallery({ startDirection = "ltr", startOpen = null }: GalleryProps) {
  const [dir, setDir] = useState<"ltr" | "rtl">(startDirection);
  const [sheet, setSheet] = useState(startOpen === "sheet" || startOpen === "sheet-popover");
  const [fixedSheet, setFixedSheet] = useState(false);
  const sample = dir === "rtl" ? arabicSample : spanishSample;
  const close = (): void => {
    setSheet(false);
  };
  const closeFixed = (): void => {
    setFixedSheet(false);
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
        {grows.map((grow) => (
          <Specimen key={grow} title={`Tags, grow ${grow}`}>
            <TagRow sample={sample} grow={grow} />
          </Specimen>
        ))}
        <Specimen title="Next button">
          <div className="gallery__stack">
            <NocheNextButton label={sample.button} course={sample.course} onPress={nothing} />
          </div>
        </Specimen>
        <Specimen title="Next button, small">
          <NocheNextButton label={sample.button} course={sample.course} small onPress={nothing} />
        </Specimen>
        <Specimen title="Quiet buttons and pills">
          <Controls sample={sample} />
        </Specimen>
        <Specimen title="Cards, chips and section label">
          <Cards sample={sample} />
        </Specimen>
        <Specimen title="Switch rows">
          <Switches sample={sample} />
        </Specimen>
        <Specimen title="Segmented controls">
          <Segments key={dir} sample={sample} />
        </Specimen>
        <Specimen title="Progress bars">
          <Bars />
        </Specimen>
        <Specimen title="Tab bar">
          <Tabs sample={sample} />
        </Specimen>
        <Specimen title="Mic, six states">
          <Mics sample={sample} />
        </Specimen>
        <Specimen title="Caption, three sizes">
          <Captions sample={sample} startOpen={startOpen} />
        </Specimen>
        <Specimen title="Sheet">
          <div className="gallery__row">
            <NocheOutlineButton
              label="Open sheet"
              onPress={() => {
                setSheet(true);
              }}
            />
            <NocheOutlineButton
              label="Open fixed sheet"
              onPress={() => {
                setFixedSheet(true);
              }}
            />
          </div>
        </Specimen>
        <Specimen title="Icons">
          <div className="gallery__icons">
            {galleryIcons.map((icon) => (
              <div key={icon} className="gallery__icon">
                <NocheIcon icon={icon} size={24} />
                <span className={typeClass("label")}>{icon}</span>
              </div>
            ))}
          </div>
        </Specimen>
        <NocheSheet open={sheet} title="Sheet" onClose={close}>
          <NocheCaption course={sample.course} words={sample.caption} defaultOpenIndex={startOpen === "sheet-popover" ? 1 : undefined} onReplayWord={nothing} />
          <NocheNextButton label={sample.button} course={sample.course} onPress={close} />
        </NocheSheet>
        <NocheSheet open={fixedSheet} dismissible={false} title="Fixed sheet" onClose={closeFixed}>
          <NocheNextButton label={sample.button} course={sample.course} onPress={closeFixed} />
        </NocheSheet>
      </div>
    </NocheRoot>
  );
}
