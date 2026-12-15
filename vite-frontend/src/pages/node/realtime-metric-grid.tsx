import { Activity, WifiOff } from "lucide-react";

import { KpiCell, KpiStrip } from "@/components/stat-card";
import { UsageBar } from "@/components/usage-meter";
import {
  formatBytesPerSecond,
  formatUptime,
  type RealtimeNodeMetric,
} from "@/pages/node/monitor-format";

interface RealtimeMetricGridProps {
  metric: RealtimeNodeMetric | null;
  /** Used only to word the empty state. */
  online?: boolean;
}

export function RealtimeMetricGrid({
  metric,
  online = true,
}: RealtimeMetricGridProps) {
  if (!metric) {
    return (
      <p className="chart-empty app-surface min-h-0 justify-start px-4 py-3">
        {online ? <Activity size={14} /> : <WifiOff size={14} />}
        {online
          ? "节点在线，正在等待上报实时指标（CPU、内存、磁盘、网络）"
          : "节点离线，暂无实时指标"}
      </p>
    );
  }

  const [down, downUnit] = formatBytesPerSecond(metric.netInSpeed).split(" ");
  const [up, upUnit] = formatBytesPerSecond(metric.netOutSpeed).split(" ");
  const percentCell = (label: string, percent: number) => (
    <KpiCell
      label={label}
      meter={<UsageBar label={label} percent={percent} />}
      unit="%"
      value={percent.toFixed(1)}
    />
  );

  return (
    <KpiStrip columns={6} label="实时指标">
      {percentCell("CPU", metric.cpuUsage)}
      {percentCell("内存", metric.memoryUsage)}
      {percentCell("磁盘", metric.diskUsage)}
      <KpiCell
        caption={<span>入站</span>}
        label="下行速度"
        unit={downUnit}
        value={down}
      />
      <KpiCell
        caption={<span>出站</span>}
        label="上行速度"
        unit={upUnit}
        value={up}
      />
      <KpiCell
        caption={
          <span>
            负载 {metric.load1.toFixed(2)} · {metric.load5.toFixed(2)} ·{" "}
            {metric.load15.toFixed(2)}
          </span>
        }
        className="kpi-duration"
        label="运行时间"
        value={formatUptime(metric.uptime)}
      />
    </KpiStrip>
  );
}
