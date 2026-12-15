import {
  Area,
  AreaChart,
  CartesianGrid,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from "recharts";
import { ChartLine } from "lucide-react";

import { Card } from "@/components/ui/card";
import {
  chartAxisProps,
  chartTimeAxisProps,
  chartLineProps,
  ChartNowMarker,
  ChartStamps,
  chartTooltipProps,
} from "@/components/chart-theme";

interface FlowChartPoint {
  time: string;
  flow: number;
}

interface FlowChartCardProps {
  hasData: boolean;
  chartData: FlowChartPoint[];
  formatFlow: (value: number) => string;
}

const compactBytes = (value: number | string) => {
  const v = typeof value === "number" ? value : Number(value);

  if (!Number.isFinite(v)) return String(value);
  if (v === 0) return "0";
  if (v < 1024) return `${v}B`;
  if (v < 1024 ** 2) return `${Math.round(v / 1024)}K`;
  if (v < 1024 ** 3) return `${Math.round(v / 1024 ** 2)}M`;

  return `${(v / 1024 ** 3).toFixed(1)}G`;
};

export const FlowChartCard = ({
  hasData,
  chartData,
  formatFlow,
}: FlowChartCardProps) => {
  const total = chartData.reduce((sum, point) => sum + point.flow, 0);
  const peak = chartData.reduce(
    (max, point) => (point.flow > max.flow ? point : max),
    { time: "", flow: 0 },
  );
  // An all-zero series is a flat line on an arbitrary axis; say so instead.
  const showChart = hasData && total > 0;
  const latest = chartData[chartData.length - 1];

  return (
    <Card className="dash-panel dash-flow-card">
      <div className="dash-panel-head">
        <h2 className="dash-panel-title">近 24 小时流量</h2>
        <span className="dash-panel-desc">按小时统计</span>
      </div>
      {!showChart ? (
        <p className="chart-empty">
          <ChartLine size={18} />
          {hasData ? "近 24 小时没有产生流量" : "暂无流量统计数据"}
        </p>
      ) : (
        <>
          <div className="flow-chart chart-frame">
            <ResponsiveContainer height="100%" width="100%">
              <AreaChart
                data={chartData}
                margin={{ top: 16, right: 28, left: 0, bottom: 0 }}
              >
                <defs>
                  <linearGradient
                    id="dashboard-flow-fill"
                    x1="0"
                    x2="0"
                    y1="0"
                    y2="1"
                  >
                    <stop
                      offset="0%"
                      stopColor="var(--native-glow)"
                      stopOpacity={0.17}
                    />
                    <stop
                      offset="100%"
                      stopColor="var(--native-glow)"
                      stopOpacity={0.005}
                    />
                  </linearGradient>
                </defs>
                <CartesianGrid
                  stroke="var(--border)"
                  strokeDasharray="4 5"
                  vertical={false}
                />
                <XAxis {...chartTimeAxisProps} />
                <YAxis
                  {...chartAxisProps}
                  tickFormatter={compactBytes}
                  width={53}
                />
                <Tooltip
                  content={({
                    active,
                    payload,
                    label,
                  }: {
                    active?: boolean;
                    payload?: Array<{ value?: number | string }>;
                    label?: string | number;
                  }) => {
                    if (!active || !payload?.length) return null;
                    const value = Number(payload[0]?.value);

                    return (
                      <div style={chartTooltipProps.contentStyle}>
                        <p style={chartTooltipProps.labelStyle}>{label}</p>
                        <p className="text-[12.5px] font-semibold tabular-nums text-foreground">
                          {formatFlow(Number.isFinite(value) ? value : 0)}
                        </p>
                      </div>
                    );
                  }}
                  cursor={chartTooltipProps.cursor}
                />
                <Area
                  {...chartLineProps}
                  dataKey="flow"
                  fill="url(#dashboard-flow-fill)"
                  fillOpacity={1}
                  stroke="var(--native-glow)"
                />
                <ChartNowMarker time={latest?.time} value={latest?.flow} />
              </AreaChart>
            </ResponsiveContainer>
          </div>
          <ChartStamps
            values={[
              { label: "合计", value: formatFlow(total) },
              { label: `峰值 · ${peak.time}`, value: formatFlow(peak.flow) },
              {
                label: `本小时 · ${latest?.time ?? ""}`,
                value: formatFlow(latest?.flow ?? 0),
              },
            ]}
          />
        </>
      )}
    </Card>
  );
};
