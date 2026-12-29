import type { CSSProperties } from "react";

import { ReferenceDot } from "recharts";

export const chartStrokes = {
  primary: "var(--native-tint)",
  comparison: "var(--line-5)",
  context: "var(--line-7)",
  inbound: "var(--flow-in)",
  outbound: "var(--flow-out)",
} as const;

export function chartDash(stroke: string) {
  if (stroke === chartStrokes.context) return "4 3";

  return undefined;
}

export const chartTooltipProps = {
  contentStyle: {
    background: "var(--native-surface)",
    border: "1px solid var(--native-rim)",
    borderRadius: "var(--native-radius-ribbon)",
    boxShadow: "var(--native-floating-shadow)",
    color: "var(--native-ink)",
    padding: "7px 10px",
    fontSize: 12.5,
  } satisfies CSSProperties,
  labelStyle: { color: "var(--native-ink-2)", marginBottom: 2 },
  itemStyle: { fontSize: 12.5, padding: 0, fontVariantNumeric: "tabular-nums" },
  cursor: { stroke: "var(--native-hairline)", strokeWidth: 1 },
};

export const chartAxisProps = {
  axisLine: false,
  tickLine: false,
  tick: { fill: "currentColor", fontSize: 11 },
  tickMargin: 6,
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
  strokeWidth: 2,
  strokeLinecap: "round",
  type: "monotone",
  activeDot: { r: 4.5, stroke: "var(--native-surface)", strokeWidth: 2 },
  isAnimationActive: false,
} as const;

/** Marks the most recent observed point as a stop: a ring on the line. */
export function ChartNowMarker({
  time,
  value,
  stroke = chartStrokes.primary,
}: {
  time?: string;
  value?: number | null;
  stroke?: string;
}) {
  if (time === undefined || value == null || !Number.isFinite(value))
    return null;

  return (
    <ReferenceDot
      fill="var(--native-surface)"
      ifOverflow="visible"
      r={4.5}
      stroke={stroke}
      strokeWidth={2.5}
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
