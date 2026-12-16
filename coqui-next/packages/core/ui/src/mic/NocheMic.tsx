import type { CSSProperties } from "react";
import { a11yLabel } from "../a11y/labels.ts";
import type { NocheA11yRole } from "../a11y/labels.ts";
import { NocheIcon } from "../icons/NocheIcon.tsx";
import { courseAttributes } from "../language/course.ts";
import type { CourseLanguage } from "../language/course.ts";
import { nocheLoops } from "../motion/motion.ts";
import { useNextAction } from "../screen/nextAction.ts";
import { typeClass } from "../tokens/type.ts";
import "../controls/controls.css";
import { barMotion, micBars } from "./bars.ts";
import "./mic.css";

export type NocheMicState = "ready" | "listening" | "thinking" | "theySpeak" | "right" | "notYet";

export const nocheMicStates: readonly NocheMicState[] = ["ready", "listening", "thinking", "theySpeak", "right", "notYet"];

const roles: Readonly<Record<NocheMicState, NocheA11yRole>> = {
  ready: "micReady",
  listening: "micListening",
  thinking: "micThinking",
  theySpeak: "micTheySpeak",
  right: "micRight",
  notYet: "micNotYet",
};

export interface NocheMicProps {
  readonly state: NocheMicState;
  /** The word under the disc for each state, in the course language. Always a prop, never built in. */
  readonly words: Readonly<Record<NocheMicState, string>>;
  readonly course: CourseLanguage;
  /** Voice level from 0 to 1, for the bars. */
  readonly level?: number;
  /** Absent: the disc is not pressable (it stays focusable, so focus survives state changes). */
  readonly onPress?: (() => void) | undefined;
  /** No bars, and the word in the text colour. The disc is unchanged. */
  readonly quiet?: boolean;
  /** The 14 px word instead of 16 px. */
  readonly compactLabel?: boolean;
  /** CSS px between the disc and its word. */
  readonly labelGap?: number;
  /** What a screen reader says for the button, when it is not the English table. */
  readonly ariaLabel?: string | undefined;
}

const iconStroke: Readonly<Record<NocheMicState, number>> = {
  ready: 2,
  listening: 2,
  thinking: 2,
  theySpeak: 2,
  right: 3,
  notYet: 2,
};

function Bars({ side, level, tone }: { readonly side: "start" | "end"; readonly level: number; readonly tone: string }) {
  const start = side === "start";
  return (
    <span className="noche-mic__bars" data-side={side} data-tone={tone} aria-hidden="true">
      {Array.from({ length: micBars.perSide }, (_, index) => {
        const motion = barMotion(level, start, index);
        const style = {
          "--bar-still": `${String(motion.still)}px`,
          "--bar-lo": `${String(motion.lo)}px`,
          "--bar-hi": `${String(motion.hi)}px`,
          "--bar-delay": `${String(-motion.phase * nocheLoops.levelCycle)}ms`,
        } as CSSProperties;
        return <span key={index} className="noche-mic__bar" style={style} />;
      })}
    </span>
  );
}

function Face({ state }: { readonly state: NocheMicState }) {
  if (state === "thinking") {
    return (
      <span className="noche-mic__dots" aria-hidden="true">
        {[0, 1, 2].map((index) => (
          <span key={index} className="noche-mic__dot" style={{ "--dot-delay": `${String(index * 150 - nocheLoops.thinkingCycle)}ms` } as CSSProperties} />
        ))}
      </span>
    );
  }
  const icon = state === "right" ? "check" : state === "notYet" ? "replay" : "mic";
  return <NocheIcon icon={icon} size={state === "right" ? 44 : 40} strokeWidth={iconStroke[state]} />;
}

/**
 * The speaking microphone: a 96 px disc, flanking voice bars while it listens or they speak, and
 * the status word under it. Ready is orange and asks the screen for it; a miss is an outline with the
 * replay icon, never red and never shaking. Nothing here lets a learner mark themselves right.
 */
export function NocheMic({ state, words, course, level = 0, onPress, quiet = false, compactLabel = false, labelGap = 16, ariaLabel }: NocheMicProps) {
  const granted = useNextAction(state === "ready" && onPress !== undefined, "NocheMic");
  const look = state === "ready" && !granted ? "ready-quiet" : state;
  const bars = !quiet && (state === "listening" || state === "theySpeak");
  const tone = state === "listening" ? "listening" : "other";
  const label = ariaLabel ?? a11yLabel(roles[state]);
  return (
    <div className="noche-mic" data-state={state} data-look={look} data-quiet={quiet ? "true" : "false"} style={{ "--mic-label-gap": `${String(labelGap)}px` } as CSSProperties}>
      <div className="noche-mic__row">
        {bars && <Bars side="start" level={level} tone={tone} />}
        <span className="noche-mic__stage">
          <span className="noche-mic__ring" aria-hidden="true" />
          <button
            type="button"
            className="noche-pressable noche-mic__disc"
            aria-label={label}
            aria-disabled={onPress === undefined ? "true" : undefined}
            onClick={onPress}
          >
            <Face state={state} />
          </button>
        </span>
        {bars && <Bars side="end" level={level} tone={tone} />}
      </div>
      <div
        {...courseAttributes(course)}
        translate="no"
        role="status"
        className={`${typeClass(compactLabel ? "buttonStrong" : "micWord")} noche-mic__word`}
      >
        {words[state]}
      </div>
    </div>
  );
}
