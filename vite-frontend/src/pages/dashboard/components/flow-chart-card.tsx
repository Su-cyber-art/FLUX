import {
  Bar,
  BarChart,
  CartesianGrid,
  Cell,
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
        {showChart && (
          <dl className="dash-chart-stats">
            <div>
              <dt>合计</dt>
              <dd>{formatFlow(total)}</dd>
            </div>
            <div>
              <dt>峰值 {peak.time}</dt>
              <dd>{formatFlow(peak.flow)}</dd>
            </div>
            <div>
              <dt>本小时</dt>
              <dd>{formatFlow(latest?.flow ?? 0)}</dd>
            </div>
          </dl>
        )}
      </div>
      {!showChart ? (
        <p className="chart-empty">
          <ChartLine size={18} />
          {hasData ? "近 24 小时没有产生流量" : "暂无流量统计数据"}
        </p>
      ) : (
        <div className="flow-chart chart-frame">
          <ResponsiveContainer height="100%" width="100%">
            <BarChart
              barCategoryGap="22%"
              data={chartData}
              margin={{ top: 8, right: 12, left: 0, bottom: 0 }}
            >
              <CartesianGrid stroke="var(--native-hairline)" vertical={false} />
              <XAxis {...chartTimeAxisProps} />
              <YAxis
                {...chartAxisProps}
                tickCount={4}
                tickFormatter={compactBytes}
                width={46}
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
                      <p className="font-semibold tabular-nums text-foreground">
                        {formatFlow(Number.isFinite(value) ? value : 0)}
                      </p>
                    </div>
                  );
                }}
                cursor={{ fill: "var(--native-well)" }}
              />
              <Bar
                dataKey="flow"
                isAnimationActive={false}
                maxBarSize={26}
                minPointSize={2}
                radius={[3, 3, 0, 0]}
              >
                {chartData.map((point) => (
                  <Cell
                    key={point.time}
                    fill="var(--native-tint)"
                    fillOpacity={point.time === peak.time ? 1 : 0.5}
                  />
                ))}
              </Bar>
            </BarChart>
          </ResponsiveContainer>
        </div>
      )}
    </Card>
  );
};
