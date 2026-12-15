import type { ReactNode } from "react";

import { cn } from "@/lib/utils";

export function KpiStrip({
  columns = 4,
  className,
  children,
  label,
}: {
  columns?: 2 | 4 | 6;
  className?: string;
  children: ReactNode;
  /** Accessible name for the group of metrics. */
  label?: string;
}) {
  return (
    <div className={cn("kpi-group", className)}>
      <div
        aria-label={label}
        className="kpi-strip"
        data-columns={columns}
        role={label ? "group" : undefined}
      >
        {children}
      </div>
    </div>
  );
}

export interface KpiCellProps {
  label: ReactNode;
  value: ReactNode;
  /** Muted text after the value, e.g. "/ 100 GB". */
  unit?: ReactNode;
  /** Right side of the label row, e.g. a percentage. */
  aside?: ReactNode;
  /** One-line caption under the value. */
  caption?: ReactNode;
  /** Thin meter between value and caption. */
  meter?: ReactNode;
  className?: string;
}

export function KpiCell({
  label,
  value,
  unit,
  aside,
  caption,
  meter,
  className,
}: KpiCellProps) {
  return (
    <div className={cn("kpi-cell native-glass", className)}>
      <div className="kpi-label">
        <span>{label}</span>
        {aside && <span className="kpi-label-aside">{aside}</span>}
      </div>
      <div className="kpi-value">
        <span className="kpi-value-main">{value}</span>
        {unit && <span className="kpi-unit">{unit}</span>}
      </div>
      {meter && <div className="kpi-meter">{meter}</div>}
      {caption && <div className="kpi-caption">{caption}</div>}
    </div>
  );
}
