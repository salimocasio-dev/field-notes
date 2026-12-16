import { nocheIcons } from "./icons.ts";
import type { NocheIconData, NocheIconName } from "./icons.ts";
import "./icon.css";

export interface NocheIconProps {
  /** A board icon by name, or icon data. */
  readonly icon: NocheIconName | NocheIconData;
  /** CSS px. */
  readonly size?: number;
  /** Overrides the icon's stroke when a board draws the same path a little heavier. */
  readonly strokeWidth?: number;
  /** Only for an icon that is the whole content of something; usually the control carries the name. */
  readonly label?: string;
  readonly className?: string;
}

function isName(icon: NocheIconName | NocheIconData): icon is NocheIconName {
  return typeof icon === "string";
}

/** An inline SVG in `currentColor`. Hidden from screen readers unless it has a `label`. */
export function NocheIcon({ icon, size = 24, strokeWidth, label, className }: NocheIconProps) {
  const data = isName(icon) ? nocheIcons[icon] : icon;
  const width = strokeWidth ?? data.strokeWidth;
  const accessible = label === undefined ? { "aria-hidden": true } : { role: "img", "aria-label": label };
  const svg = (
    <svg
      {...accessible}
      className={className ? `noche-icon ${className}` : "noche-icon"}
      width={size}
      height={size}
      viewBox={`0 0 ${String(data.viewBox)} ${String(data.viewBox)}`}
      fill="none"
      stroke="currentColor"
      strokeLinecap="round"
      strokeLinejoin="round"
      focusable="false"
    >
      {data.shapes.map((shape) => (
        <path
          key={shape.d}
          d={shape.d}
          fill={shape.fill ? "currentColor" : "none"}
          stroke={shape.stroke && width > 0 ? "currentColor" : "none"}
          strokeWidth={width}
        />
      ))}
    </svg>
  );
  // An icon that points sits in an HTML span that mirrors, because CSS direction rules do not reach inside SVG.
  return data.matchTextDirection ? (
    <span className="noche-icon-mirror" data-mirror="true">
      {svg}
    </span>
  ) : (
    svg
  );
}
