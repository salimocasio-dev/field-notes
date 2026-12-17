import { typeClass } from "@coqui/ui";
import type { MeDayBar } from "./me-data.ts";

export interface StudyBarChartProps {
  readonly items: readonly MeDayBar[];
  readonly goal?: number;
  readonly barAreaHeight?: number;
  readonly minBarHeight?: number;
  readonly semanticLabel: string;
}

const DEFAULT_BAR_AREA_HEIGHT = 64;
const DEFAULT_MIN_BAR_HEIGHT = 12;

/**
 * Accessible 7-day vertical study minutes chart with dashed horizontal goal line
 * and a 12 px minimum bar height for positive durations.
 */
export function StudyBarChart({
  items,
  goal,
  barAreaHeight = DEFAULT_BAR_AREA_HEIGHT,
  minBarHeight = DEFAULT_MIN_BAR_HEIGHT,
  semanticLabel,
}: StudyBarChartProps) {
  let scaleMax = 0;
  for (const item of items) {
    if (Number.isFinite(item.minutes) && item.minutes > scaleMax) {
      scaleMax = item.minutes;
    }
  }
  const hasGoal = goal !== undefined && Number.isFinite(goal) && goal > 0;
  if (hasGoal) {
    scaleMax = Math.max(scaleMax, goal);
  }

  const floor = Math.min(minBarHeight, barAreaHeight);
  const heightForValue = (value: number): number => {
    if (barAreaHeight <= 0 || scaleMax <= 0 || !Number.isFinite(value) || value <= 0) {
      return 0;
    }
    const ratio = Math.min(1, Math.max(0, value / scaleMax));
    return floor + ratio * (barAreaHeight - floor);
  };

  const goalBottom =
    hasGoal && scaleMax > 0 && goal <= scaleMax ? heightForValue(goal) : undefined;

  return (
    <div className="profile-chart" role="img" aria-label={semanticLabel}>
      <div className="profile-chart__area" aria-hidden="true">
        {goalBottom !== undefined && (
          <div
            className="profile-chart__goal"
            data-testid="me-study-goal-line"
            style={{ bottom: `${String(goalBottom)}px` }}
          />
        )}
        {items.map((item, index) => {
          const height = heightForValue(item.minutes);
          const barClass = item.isToday
            ? "profile-chart__bar profile-chart__bar--today"
            : "profile-chart__bar";
          return (
            <div key={item.dayKey} className="profile-chart__col">
              {height > 0 && (
                <div
                  className={barClass}
                  data-testid={`me-study-bar-${String(index)}`}
                  style={{ blockSize: `${String(height)}px` }}
                />
              )}
            </div>
          );
        })}
      </div>
      <div className="profile-chart__labels" aria-hidden="true">
        {items.map((item) => (
          <span
            key={item.dayKey}
            className={
              item.isToday
                ? `${typeClass("tabLabelOn")} profile-chart__day profile-chart__day--today`
                : `${typeClass("tabLabel")} profile-chart__day`
            }
          >
            {item.label}
          </span>
        ))}
      </div>
    </div>
  );
}
