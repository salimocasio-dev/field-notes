import { useState } from "react";
import { NocheCard, NocheChip, NocheProgressBar, NocheSectionLabel, NocheSegmented, NocheSwitchRow, NocheTabBar } from "../../src/index.ts";
import type { NocheTabId } from "../../src/index.ts";
import type { Sample } from "./samples.ts";

const nothing = (): void => undefined;

/** The shared rows and cards, in the course language of the sample. */
export function Cards({ sample }: { readonly sample: Sample }) {
  return (
    <div className="gallery__stack">
      <NocheSectionLabel label={sample.section} course={sample.course} trailing={<NocheChip label={sample.count} course={sample.course} />} />
      <NocheCard>{sample.card}</NocheCard>
      <NocheCard variant="highlight">{sample.card}</NocheCard>
      <NocheCard variant="dashed" padding={24}>
        {sample.card}
      </NocheCard>
      <NocheCard onPress={nothing} ariaLabel="Open the review">
        {sample.card}
      </NocheCard>
      <div className="gallery__row">
        <NocheChip label={sample.chip} course={sample.course} />
        <NocheChip label={sample.card} course={sample.course} />
      </div>
    </div>
  );
}

export function Switches({ sample }: { readonly sample: Sample }) {
  const [first, setFirst] = useState(true);
  const [second, setSecond] = useState(false);
  return (
    <div className="gallery__stack">
      <NocheSwitchRow label={sample.switchLabel} subtitle={sample.switchSubtitle} course={sample.course} checked={first} onChange={setFirst} />
      <NocheSwitchRow label={sample.switchLabel} course={sample.course} checked={second} onChange={setSecond} />
      <NocheSwitchRow label={sample.switchLabel} subtitle={sample.switchSubtitle} course={sample.course} checked />
    </div>
  );
}

export function Segments({ sample }: { readonly sample: Sample }) {
  const [named, setNamed] = useState(sample.segments[1]);
  const [minutes, setMinutes] = useState(10);
  const [spacing, setSpacing] = useState<"tight" | "normal" | "loose">("normal");
  return (
    <div className="gallery__stack">
      <NocheSegmented ariaLabel="Speed" selected={named} onChange={setNamed} options={sample.segments.map((value) => ({ value, label: value, course: sample.course }))} />
      <NocheSegmented
        ariaLabel="Minutes"
        large
        selected={minutes}
        onChange={setMinutes}
        options={[5, 10, 15, 20].map((value) => ({ value, label: String(value) }))}
      />
      <NocheSegmented
        ariaLabel="Line spacing"
        compact
        selected={spacing}
        onChange={setSpacing}
        options={[
          { value: "tight", icon: "lineSpacingTight", ariaLabel: "Tight" },
          { value: "normal", icon: "lineSpacingNormal", ariaLabel: "Normal" },
          { value: "loose", icon: "lineSpacingLoose", ariaLabel: "Loose" },
        ]}
      />
      <NocheSegmented
        ariaLabel="Skill"
        role="tablist"
        selected="read"
        onChange={nothing}
        options={[
          { value: "listen", label: "Listening", icon: "headphones", iconSize: 18 },
          { value: "read", label: "Reading", icon: "chapters", iconSize: 18 },
          { value: "speak", label: "Speaking", muted: true },
        ]}
      />
    </div>
  );
}

export function Bars() {
  return (
    <div className="gallery__stack">
      <NocheProgressBar value={0.35} />
      <NocheProgressBar value={0.6} tone="next" />
      <NocheProgressBar value={0.8} tone="listening" />
      <NocheProgressBar value={0.5} tone="right" thin />
      <NocheProgressBar value={1} tone="bar" label="Done" />
      <NocheProgressBar value={0} />
    </div>
  );
}

export function Tabs({ sample }: { readonly sample: Sample }) {
  const [tab, setTab] = useState<NocheTabId | null>("words");
  return (
    <div className="gallery__tabs">
      <NocheTabBar selected={tab} names={sample.tabs} course={sample.course} onSelect={setTab} />
    </div>
  );
}
