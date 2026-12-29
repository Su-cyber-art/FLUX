import { Progress } from "@mantine/core";
import { ArrowDown, ArrowUp } from "lucide-react";

import { DistroIcon, parseDistroFromVersion } from "@/components/distro-icon";
import { uiColor, usageTone } from "@/components/ui/shared";
import {
  RealtimeNodeMetric,
  formatBytesPerSecond,
  formatUptime,
} from "@/pages/node/monitor-format";

const DASH = "—";

function UsageMetric({
  label,
  value,
}: {
  label: string;
  value: number | null;
}) {
  return (
    <div className="node-metric">
      <span className="node-metric-label">{label}</span>
      <Progress
        aria-label={label}
        className="flex-1"
        color={uiColor(usageTone(value ?? 0))}
        size={5}
        value={value ?? 0}
      />
      <span className="node-metric-value">
        {value === null ? DASH : `${value.toFixed(0)}%`}
      </span>
    </div>
  );
}

export function ServerCard({
  node,
  metric,
  onClick,
}: {
  node: any;
  metric: RealtimeNodeMetric | null;
  onClick?: () => void;
}) {
  const isOnline = node.connectionStatus === "online";
  const distro = parseDistroFromVersion(node.version);
  const live = isOnline && metric ? metric : null;

  return (
    <button
      className="mon-tile native-glass"
      data-idle={live ? undefined : ""}
      type="button"
      onClick={onClick}
    >
      <div className="mon-tile-head">
        <DistroIcon
          className={`h-4 w-4 shrink-0 ${isOnline ? "text-default-500" : "text-default-400"}`}
          distro={distro}
        />
        <span className="mon-tile-name">{node.name}</span>
        <span
          className="status-dot mon-tile-sub"
          data-tone={isOnline ? (live ? "success" : "warning") : "danger"}
        >
          {isOnline ? (live ? "在线" : "等待上报") : "离线"}
        </span>
      </div>

      <div className="node-metric-grid">
        <UsageMetric label="CPU" value={live ? live.cpuUsage : null} />
        <UsageMetric label="内存" value={live ? live.memoryUsage : null} />
      </div>

      <div className="mon-tile-foot">
        <span className="flex gap-2.5 text-foreground">
          <span className="flow-figure" data-dir="in" title="下载速度">
            <ArrowDown aria-hidden size={11} />
            {live ? formatBytesPerSecond(live.netInSpeed) : DASH}
          </span>
          <span className="flow-figure" data-dir="out" title="上传速度">
            <ArrowUp aria-hidden size={11} />
            {live ? formatBytesPerSecond(live.netOutSpeed) : DASH}
          </span>
        </span>
        <span>
          负载 {metric ? metric.load1.toFixed(2) : DASH}，运行{" "}
          {metric ? formatUptime(metric.uptime) : DASH}
        </span>
      </div>
    </button>
  );
}
