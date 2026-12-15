import { useId, type CSSProperties } from "react";
import { ReferenceDot } from "recharts";

export const chartStrokes = {
  primary: "var(--native-tint)",
  comparison: "var(--native-compare)",
  context: "var(--native-ink-3)",
} as const;

export function chartDash(stroke: string) {
  if (stroke === chartStrokes.comparison) return "5 3";
  if (stroke === chartStrokes.context) return "1 4";

  return undefined;
}

export const chartTooltipProps = {
  contentStyle: {
    background: "var(--native-glass-fill)",
    backdropFilter: "var(--native-backdrop)",
    border: "0.5px solid var(--native-rim)",
    borderRadius: "var(--native-radius-tile)",
    boxShadow: "var(--native-shadow)",
    color: "var(--native-ink)",
    padding: "8px 12px",
    fontSize: 13,
  } satisfies CSSProperties,
  labelStyle: { color: "var(--native-ink-2)", marginBottom: 2 },
  itemStyle: { fontSize: 13, padding: 0, fontVariantNumeric: "tabular-nums" },
  cursor: { stroke: "var(--native-hairline)", strokeWidth: 1 },
};

export const chartAxisProps = {
  axisLine: false,
  tickLine: false,
  tick: { fill: "currentColor", fontSize: 12 },
  tickMargin: 8,
} as const;

export const chartTimeAxisProps = {
  ...chartAxisProps,
  axisLine: { stroke: "var(--native-hairline)" },
  dataKey: "time",
  interval: "preserveStartEnd",
  minTickGap: 32,
} as const;

export const chartLineProps = {
  dot: false,
  strokeWidth: 2.25,
  strokeLinecap: "round",
  type: "monotone",
  activeDot: { r: 5, stroke: "var(--native-marker-rim)", strokeWidth: 2 },
  isAnimationActive: false,
} as const;

/** Highlight the most recent observed point without extrapolating a series. */
export function ChartNowMarker({
  time,
  value,
}: {
  time?: string;
  value?: number | null;
}) {
  const glow = useId();

  if (time === undefined || value == null || !Number.isFinite(value))
    return null;

  return (
    <ReferenceDot
      ifOverflow="visible"
      shape={({ cx, cy }: { cx: number; cy: number }) => (
        <g aria-hidden className="chart-now-marker" pointerEvents="none">
          <defs>
            <radialGradient id={glow}>
              <stop
                offset="0%"
                stopColor="var(--native-glow)"
                stopOpacity="0.8"
              />
              <stop
                offset="100%"
                stopColor="var(--native-glow)"
                stopOpacity="0"
              />
            </radialGradient>
          </defs>
          <circle
            className="chart-now-glow"
            cx={cx}
            cy={cy}
            fill={`url(#${glow})`}
            r={13}
          />
          <circle
            cx={cx}
            cy={cy}
            fill={chartStrokes.primary}
            r={5}
            stroke="var(--native-marker-rim)"
            strokeWidth={2}
          />
        </g>
      )}
      x={time}
      y={value}
    />
  );
}

export function ChartStamps({
  values,
}: {
  values: { label: string; value: string; stroke?: string }[];
}) {
  return (
    <dl className="chart-stamps">
      {values.map(({ label, value, stroke }) => (
        <div key={label} className="chart-stat">
          <dt>
            {stroke && (
              <svg aria-hidden className="chart-trace" viewBox="0 0 18 8">
                <path
                  d="M1 4H17"
                  stroke={stroke}
                  strokeDasharray={chartDash(stroke)}
                  strokeLinecap="round"
                  strokeWidth={2}
                />
              </svg>
            )}
            {label}
          </dt>
          <dd>{value}</dd>
        </div>
      ))}
    </dl>
  );
}
