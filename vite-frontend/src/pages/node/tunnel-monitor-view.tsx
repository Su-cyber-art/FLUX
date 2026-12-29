import type {
  MonitorTunnelApiItem,
  TunnelMetricApiItem,
  TunnelQualityApiItem,
  TunnelQualityCandidateHopApiItem,
  TunnelQualityChainDetailsApiItem,
  TunnelQualityHopApiItem,
} from "@/api/types";

import React, {
  useCallback,
  useEffect,
  useMemo,
  useRef,
  useState,
} from "react";
import {
  LineChart,
  Line,
  XAxis,
  YAxis,
  Tooltip,
  ResponsiveContainer,
} from "recharts";
import {
  RefreshCw,
  ArrowLeft,
  Activity,
  WifiOff,
  ArrowRight,
  ChartLine,
} from "lucide-react";
import {
  ActionIcon,
  Loader,
  Tooltip as MantineTooltip,
  Button,
  Select,
  Table,
} from "@mantine/core";

import toast from "@/lib/notifications";
import { formatTraffic } from "@/utils/traffic";
import {
  getMonitorTunnels,
  getTunnelMetrics,
  getMonitorTunnelQuality,
  getMonitorTunnelQualityHistory,
  getConfigByName,
} from "@/api";
import { LineBadge } from "@/components/line-badge";
import { KpiCell, KpiStrip } from "@/components/stat-card";
import { Card } from "@/components/ui/card";
import { EmptyStateCard } from "@/components/page-state";
import {
  chartAxisProps,
  chartTimeAxisProps,
  chartStrokes,
  chartDash,
  ChartNowMarker,
  ChartStamps,
  chartLineProps,
  chartTooltipProps,
} from "@/components/chart-theme";
import {
  DEFAULT_TUNNEL_QUALITY_INTERVAL_SEC,
  parseTunnelQualityIntervalSeconds,
  TUNNEL_QUALITY_INTERVAL_CONFIG_KEY,
  tunnelQualityIntervalLabel,
} from "@/config/tunnel-quality";

interface TunnelMonitorViewProps {
  viewMode?: "list" | "grid";
}

const MONITOR_TUNNEL_QUALITY_ENABLED_CONFIG_KEY =
  "monitor_tunnel_quality_enabled";
const MONITOR_TUNNEL_QUALITY_ENABLED_EVENT =
  "monitorTunnelQualityEnabledChanged";
const DEFAULT_PROBE_TARGET_LABEL = "www.bing.com:443";

const probeTargetLabel = (quality?: TunnelQualityApiItem | null) => {
  if (!quality?.probeTargetHost || !quality.probeTargetPort) {
    return DEFAULT_PROBE_TARGET_LABEL;
  }

  const host = quality.probeTargetHost.includes(":")
    ? `[${quality.probeTargetHost}]`
    : quality.probeTargetHost;

  return `${host}:${quality.probeTargetPort}`;
};

const formatTimestamp = (ts: number, rangeMs?: number): string => {
  const date = new Date(ts);
  const includeDate = (rangeMs ?? 0) >= 24 * 60 * 60 * 1000;

  if (includeDate) {
    return date.toLocaleString("zh-CN", {
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
    });
  }

  return date.toLocaleTimeString("zh-CN", {
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
  });
};

const latencyTone = (value?: number) => {
  if (value === undefined || value < 0) return "text-default-400";
  if (value > 200) return "text-danger-ink";
  if (value > 100) return "text-warning-ink";

  return "text-foreground";
};

function LatencyValue({ value }: { value?: number }) {
  return (
    <span className={`font-medium tabular-nums ${latencyTone(value)}`}>
      {value === undefined || value < 0 ? "—" : `${value.toFixed(0)} ms`}
    </span>
  );
}

function LiveDot() {
  return <span aria-hidden className="status-dot" data-tone="success" />;
}

const UPTIME_KUMA_BARS_COUNT = 30;

function UptimeHistoryBar({
  history = [],
  type,
}: {
  history: TunnelQualityApiItem[];
  type: "entryToExit" | "exitToBing";
}) {
  const bars = [...Array(UPTIME_KUMA_BARS_COUNT)].map((_, i) => {
    const historyIndex = history.length - UPTIME_KUMA_BARS_COUNT + i;

    if (historyIndex >= 0 && historyIndex < history.length) {
      return history[historyIndex];
    }

    return null;
  });

  return (
    <div className="mon-beats">
      {bars.map((q, idx) => {
        if (!q) {
          return <div key={idx} className="mon-beat" title="暂无数据" />;
        }
        const isEntry = type === "entryToExit";
        const latency = isEntry ? q.entryToExitLatency : q.exitToBingLatency;
        const loss = isEntry ? q.entryToExitLoss : q.exitToBingLoss;
        const timeStr = new Date(q.timestamp).toLocaleTimeString("zh-CN");

        let tone = "success";
        let statusText = "优秀";

        if (q.errorMessage || (loss !== undefined && loss > 0)) {
          tone = "danger";
          statusText = q.errorMessage ? "错误" : `丢包 ${loss?.toFixed(1)}%`;
        } else if (latency < 0) {
          tone = "danger";
          statusText = "探测失败";
        } else if (latency > 200) {
          tone = "danger";
          statusText = "极差";
        } else if (latency > 100) {
          tone = "warning";
          statusText = "较差";
        }

        const displayLatency = latency >= 0 ? `${latency.toFixed(0)}ms` : "-";
        const tooltip = `${timeStr} | ${displayLatency} | ${statusText} | 测试目标: ${probeTargetLabel(q)}`;

        return (
          <div
            key={q.timestamp || idx}
            className="mon-beat cursor-help"
            data-tone={tone}
            title={tooltip}
          />
        );
      })}
    </div>
  );
}

const TIME_RANGE_OPTIONS = [
  { key: String(15 * 60 * 1000), label: "15分钟" },
  { key: String(60 * 60 * 1000), label: "1小时" },
  { key: String(6 * 60 * 60 * 1000), label: "6小时" },
  { key: String(24 * 60 * 60 * 1000), label: "24小时" },
];

function TimeRangeSelect({
  value,
  onChange,
}: {
  value: number;
  onChange: (v: number) => void;
}) {
  return (
    <Select
      required
      aria-label="时间范围"
      className="w-24"
      data={TIME_RANGE_OPTIONS.map((opt) => ({
        value: String(opt.key),
        label: opt.label,
      }))}
      size="xs"
      value={String(value)}
      onChange={(value) => {
        const v = Number(value);

        if (v > 0) onChange(v);
      }}
    />
  );
}

/** Shared panel for the tunnel history charts. */
function ChartPanel({
  title,
  rangeMs,
  onRangeChange,
  loading,
  error,
  hasData,
  emptyText,
  refreshLabel,
  onRefresh,
  values,
  children,
}: {
  title: string;
  rangeMs: number;
  onRangeChange: (v: number) => void;
  loading: boolean;
  error: string | null;
  hasData: boolean;
  emptyText: string;
  refreshLabel: string;
  onRefresh: () => void;
  values: { label: string; value: string; stroke: string }[];
  children: React.ReactNode;
}) {
  return (
    <Card className="dash-panel">
      <div data-flush className="dash-panel-head flex-wrap">
        <div className="min-w-0">
          <h2 className="dash-panel-title">{title}</h2>
        </div>
        <div className="flex items-center gap-1.5">
          <TimeRangeSelect value={rangeMs} onChange={onRangeChange} />
          <MantineTooltip label="刷新">
            <ActionIcon
              aria-label={refreshLabel}
              color="gray"
              loading={loading}
              size={30}
              variant="subtle"
              onClick={onRefresh}
            >
              <RefreshCw size={14} />
            </ActionIcon>
          </MantineTooltip>
        </div>
      </div>
      {loading ? (
        <div className="chart-empty">
          <Loader size="xs" />
          正在加载…
        </div>
      ) : error ? (
        <p className="chart-empty" data-tone="danger">
          <WifiOff size={15} />
          {error}
        </p>
      ) : hasData ? (
        <>
          <div className="chart-frame h-[220px] px-2 pb-3">{children}</div>
          <ChartStamps values={values} />
        </>
      ) : (
        <p className="chart-empty">
          <ChartLine size={15} />
          {emptyText}
        </p>
      )}
    </Card>
  );
}

interface QualityChartCardProps {
  rangeMs: number;
  onRangeChange: (v: number) => void;
  loading: boolean;
  error: string | null;
  data: Array<{
    time: string;
    entryToExit: number | null;
    exitToBing: number | null;
  }>;
  tunnelId: number;
  onRefresh: (id: number) => void;
}

const QualityChartCard = React.memo(function QualityChartCard({
  rangeMs,
  onRangeChange,
  loading,
  error,
  data,
  tunnelId,
  onRefresh,
}: QualityChartCardProps) {
  const latest = data[data.length - 1];
  const formatLatency = (value?: number | null) =>
    value == null ? "—" : `${value.toFixed(1)} ms`;

  return (
    <ChartPanel
      emptyText="所选时间范围内还没有质量记录"
      error={error}
      hasData={data.length > 0}
      loading={loading}
      rangeMs={rangeMs}
      refreshLabel="刷新质量趋势"
      title="质量趋势"
      values={[
        {
          label: "入口→出口",
          value: formatLatency(latest?.entryToExit),
          stroke: chartStrokes.primary,
        },
        {
          label: "出口→测试目标",
          value: formatLatency(latest?.exitToBing),
          stroke: chartStrokes.comparison,
        },
      ]}
      onRangeChange={onRangeChange}
      onRefresh={() => onRefresh(tunnelId)}
    >
      <ResponsiveContainer height="100%" width="100%">
        <LineChart
          data={data}
          margin={{ top: 16, right: 26, left: 0, bottom: 0 }}
        >
          <XAxis {...chartTimeAxisProps} />
          <YAxis
            {...chartAxisProps}
            tickFormatter={(v: any) => `${Number(v).toFixed(0)}ms`}
            width={48}
          />
          <Tooltip
            {...chartTooltipProps}
            formatter={(value: unknown, name: string) => {
              const n = Number(value);

              if (!Number.isFinite(n)) return "-";
              const label =
                name === "entryToExit"
                  ? "入口→出口"
                  : name === "exitToBing"
                    ? "出口→测试目标"
                    : name;

              return [`${n.toFixed(1)}ms`, label];
            }}
          />
          <Line
            {...chartLineProps}
            connectNulls
            dataKey="entryToExit"
            name="entryToExit"
            stroke={chartStrokes.primary}
          />
          <Line
            {...chartLineProps}
            connectNulls
            dataKey="exitToBing"
            name="exitToBing"
            stroke={chartStrokes.comparison}
            strokeDasharray={chartDash(chartStrokes.comparison)}
          />
          <ChartNowMarker time={latest?.time} value={latest?.entryToExit} />
        </LineChart>
      </ResponsiveContainer>
    </ChartPanel>
  );
});

interface TrafficChartCardProps {
  rangeMs: number;
  onRangeChange: (v: number) => void;
  loading: boolean;
  error: string | null;
  data: Array<{
    time: string;
    bytesIn: number;
    bytesOut: number;
    connections: number;
  }>;
  tunnelId: number;
  onRefresh: (id: number) => void;
}

const TrafficChartCard = React.memo(function TrafficChartCard({
  rangeMs,
  onRangeChange,
  loading,
  error,
  data,
  tunnelId,
  onRefresh,
}: TrafficChartCardProps) {
  const latest = data[data.length - 1];
  const yFormatter = (value: unknown) => {
    const n = Number(value);

    return formatTraffic(n);
  };

  return (
    <ChartPanel
      emptyText="所选时间范围内还没有流量记录"
      error={error}
      hasData={data.length > 0}
      loading={loading}
      rangeMs={rangeMs}
      refreshLabel="刷新流量趋势"
      title="流量趋势"
      values={[
        {
          label: "入站流量",
          value: yFormatter(latest?.bytesIn),
          stroke: chartStrokes.inbound,
        },
        {
          label: "出站流量",
          value: yFormatter(latest?.bytesOut),
          stroke: chartStrokes.outbound,
        },
      ]}
      onRangeChange={onRangeChange}
      onRefresh={() => onRefresh(tunnelId)}
    >
      <ResponsiveContainer height="100%" width="100%">
        <LineChart
          data={data}
          margin={{ top: 16, right: 26, left: 0, bottom: 0 }}
        >
          <XAxis {...chartTimeAxisProps} />
          <YAxis {...chartAxisProps} tickFormatter={yFormatter} width={64} />
          <Tooltip {...chartTooltipProps} formatter={yFormatter} />
          <Line
            {...chartLineProps}
            dataKey="bytesIn"
            name="入站流量"
            stroke={chartStrokes.inbound}
          />
          <Line
            {...chartLineProps}
            dataKey="bytesOut"
            name="出站流量"
            stroke={chartStrokes.outbound}
            strokeDasharray={chartDash(chartStrokes.outbound)}
          />
          <ChartNowMarker
            stroke={chartStrokes.inbound}
            time={latest?.time}
            value={latest?.bytesIn}
          />
        </LineChart>
      </ResponsiveContainer>
    </ChartPanel>
  );
});

const parseTunnelQualityChainDetails = (
  raw?: string,
): TunnelQualityChainDetailsApiItem => {
  if (!raw) return {};
  try {
    const parsed: unknown = JSON.parse(raw);

    // Backward-compatible with historical rows that stored the primary path
    // directly as a JSON array.
    if (Array.isArray(parsed)) {
      return { primaryPath: parsed as TunnelQualityHopApiItem[] };
    }
    if (parsed && typeof parsed === "object") {
      return parsed as TunnelQualityChainDetailsApiItem;
    }
  } catch {
    return {};
  }

  return {};
};

type TunnelTopologyHop = TunnelQualityHopApiItem & {
  errorMessage?: string;
};

interface TunnelTopologyPath {
  key: string;
  hops: TunnelTopologyHop[];
  alternativeNodeIndex?: number;
}

const tunnelTopologyHopKey = (fromNodeId: number, toNodeId: number) =>
  `${fromNodeId}:${toNodeId}`;

const buildTunnelTopologyPaths = (
  details: TunnelQualityChainDetailsApiItem,
): TunnelTopologyPath[] => {
  const primaryHops = details.primaryPath ?? [];
  const candidates = details.candidateHops ?? [];

  if (primaryHops.length === 0) {
    const publicCandidates = candidates.filter(
      (candidate) => candidate.toRole === "target",
    );
    const selected = publicCandidates.find((candidate) => candidate.selected);
    const paths: TunnelTopologyPath[] = [];

    if (selected) {
      paths.push({ key: "primary-public", hops: [selected] });
    }
    for (const candidate of publicCandidates) {
      if (candidate.selected) continue;
      paths.push({
        key: `alternative-public-${candidate.fromNodeId}`,
        hops: [candidate],
        alternativeNodeIndex: 0,
      });
    }

    return paths;
  }

  const primaryNodeIds = [
    primaryHops[0].fromNodeId,
    ...primaryHops.map((hop) => hop.toNodeId),
  ];
  const internalCandidates = candidates.filter(
    (candidate) => candidate.toRole !== "target",
  );
  const candidateHopMap = new Map<string, TunnelQualityCandidateHopApiItem>();
  const alternativeNodes = new Map<
    string,
    { column: number; nodeId: number }
  >();

  for (const candidate of internalCandidates) {
    candidateHopMap.set(
      tunnelTopologyHopKey(candidate.fromNodeId, candidate.toNodeId),
      candidate,
    );

    const sourceColumn = candidate.hopIndex;
    const targetColumn = candidate.hopIndex + 1;

    if (
      sourceColumn >= 0 &&
      sourceColumn < primaryNodeIds.length &&
      candidate.fromNodeId !== primaryNodeIds[sourceColumn]
    ) {
      alternativeNodes.set(`${sourceColumn}:${candidate.fromNodeId}`, {
        column: sourceColumn,
        nodeId: candidate.fromNodeId,
      });
    }
    if (
      targetColumn >= 0 &&
      targetColumn < primaryNodeIds.length &&
      candidate.toNodeId !== primaryNodeIds[targetColumn]
    ) {
      alternativeNodes.set(`${targetColumn}:${candidate.toNodeId}`, {
        column: targetColumn,
        nodeId: candidate.toNodeId,
      });
    }
  }

  const paths: TunnelTopologyPath[] = [{ key: "primary", hops: primaryHops }];

  for (const alternative of alternativeNodes.values()) {
    const nodeIds = [...primaryNodeIds];

    nodeIds[alternative.column] = alternative.nodeId;
    const hops: TunnelTopologyHop[] = [];

    for (let index = 0; index < nodeIds.length - 1; index += 1) {
      const fromNodeId = nodeIds[index];
      const toNodeId = nodeIds[index + 1];
      const usesPrimaryEdge =
        fromNodeId === primaryNodeIds[index] &&
        toNodeId === primaryNodeIds[index + 1];
      const hop = usesPrimaryEdge
        ? primaryHops[index]
        : candidateHopMap.get(tunnelTopologyHopKey(fromNodeId, toNodeId));

      if (!hop) break;
      hops.push(hop);
    }

    if (hops.length === primaryHops.length) {
      paths.push({
        key: `alternative-${alternative.column}-${alternative.nodeId}`,
        hops,
        alternativeNodeIndex: alternative.column,
      });
    }
  }

  return paths;
};

function TunnelTopologyPathRow({ path }: { path: TunnelTopologyPath }) {
  return (
    <div className="flex min-w-max items-center py-2">
      {path.hops.map((hop, index) => {
        const hasError =
          Boolean(hop.errorMessage) || hop.latency < 0 || hop.loss > 0;
        const colorClass =
          hop.latency < 0 || hop.errorMessage
            ? "text-danger-ink"
            : hop.loss > 0
              ? "text-warning-ink"
              : "text-success-ink";
        const borderColor = hasError ? "border-danger-line" : "";

        return (
          <React.Fragment
            key={`${path.key}-${hop.fromNodeId}-${hop.toNodeId}-${index}`}
          >
            {index === 0 ? (
              <TopologyNodeChip
                isAlternative={path.alternativeNodeIndex === 0}
                name={hop.fromNodeName}
              />
            ) : null}
            <div
              className="relative mx-1.5 flex min-w-[76px] shrink-0 flex-col items-center justify-center"
              title={hop.errorMessage}
            >
              <span
                className={`mb-1 text-[11px] font-medium tabular-nums leading-none ${colorClass}`}
              >
                {hop.latency >= 0 && !hop.errorMessage
                  ? `${hop.latency.toFixed(0)}ms`
                  : "超时"}
              </span>
              <div
                className={`relative flex h-px w-full items-center justify-end ${hop.latency < 0 || hop.errorMessage ? "bg-danger" : "bg-default-300"}`}
              >
                <ArrowRight
                  className={`absolute -right-1.5 z-10 h-3 w-3 ${colorClass}`}
                />
              </div>
              <span
                className={`mt-1.5 text-[11px] tabular-nums leading-none ${hop.errorMessage || hop.loss > 0 ? "text-warning-ink" : "text-default-500"}`}
              >
                {hop.errorMessage ? "探测失败" : `${hop.loss.toFixed(0)}% 丢包`}
              </span>
            </div>
            <TopologyNodeChip
              borderColor={borderColor}
              isAlternative={path.alternativeNodeIndex === index + 1}
              name={hop.toNodeName}
            />
          </React.Fragment>
        );
      })}
    </div>
  );
}

function TopologyNodeChip({
  name,
  isAlternative = false,
  borderColor = "",
}: {
  name: string;
  isAlternative?: boolean;
  borderColor?: string;
}) {
  return (
    <span
      className={`inline-flex shrink-0 items-center gap-1.5 rounded-md border px-2 py-0.5 ${borderColor || "border-divider"}`}
    >
      <span className="mono-value">{name}</span>
      {isAlternative ? (
        <span className="text-[11px] font-medium text-warning-ink">备选</span>
      ) : null}
    </span>
  );
}

const ForwardingChainTopology = React.memo(function ForwardingChainTopology({
  hopsStr,
}: {
  hopsStr?: string;
}) {
  const details = useMemo(
    () => parseTunnelQualityChainDetails(hopsStr),
    [hopsStr],
  );
  const topologyPaths = useMemo(
    () => buildTunnelTopologyPaths(details),
    [details],
  );

  if (topologyPaths.length === 0) return null;

  return (
    <Card className="dash-panel">
      <div className="dash-panel-head">
        <div className="flex min-w-0 items-baseline gap-2.5">
          <h2 className="dash-panel-title shrink-0">
            全链路拓扑
            {topologyPaths.length > 1 && <small>{topologyPaths.length}</small>}
          </h2>
          <span className="dash-panel-desc hidden sm:block">
            每一跳的实时连通与延迟
          </span>
        </div>
      </div>
      <ul className="dash-list max-h-80 overflow-auto">
        {topologyPaths.map((path) => (
          <li key={path.key} className="dash-row block overflow-x-auto py-1.5">
            <TunnelTopologyPathRow path={path} />
          </li>
        ))}
      </ul>
    </Card>
  );
});

export function TunnelMonitorView({
  viewMode = "grid",
}: TunnelMonitorViewProps) {
  const [tunnels, setTunnels] = useState<MonitorTunnelApiItem[]>([]);
  const [tunnelsLoading, setTunnelsLoading] = useState(false);
  const [tunnelsError, setTunnelsError] = useState<string | null>(null);
  const [accessDenied, setAccessDenied] = useState<string | null>(null);

  // Quality data from backend periodic probing (latest per tunnel)
  const [qualityMap, setQualityMap] = useState<
    Record<number, TunnelQualityApiItem>
  >({});
  const [qualityHistoryMap, setQualityHistoryMap] = useState<
    Record<number, TunnelQualityApiItem[]>
  >({});
  const initialHistoryFetched = useRef(false);
  const [qualityLoading, setQualityLoading] = useState(false);
  const qualityTimerRef = useRef<number | null>(null);
  const [monitorTunnelQualityEnabled, setMonitorTunnelQualityEnabled] =
    useState(true);
  const [tunnelQualityIntervalSec, setTunnelQualityIntervalSec] = useState(
    DEFAULT_TUNNEL_QUALITY_INTERVAL_SEC,
  );

  // Detail view state
  const [detailTunnelId, setDetailTunnelId] = useState<number | null>(null);

  // Quality history for chart (mirrors service monitor results)
  const [qualityHistory, setQualityHistory] = useState<TunnelQualityApiItem[]>(
    [],
  );
  const [qualityHistoryLoading, setQualityHistoryLoading] = useState(false);
  const [qualityHistoryError, setQualityHistoryError] = useState<string | null>(
    null,
  );
  const [qualityRangeMs, setQualityRangeMs] = useState(60 * 60 * 1000);

  // Tunnel traffic metrics for chart
  const [tunnelMetrics, setTunnelMetrics] = useState<TunnelMetricApiItem[]>([]);
  const [tunnelMetricsLoading, setTunnelMetricsLoading] = useState(false);
  const [tunnelMetricsError, setTunnelMetricsError] = useState<string | null>(
    null,
  );
  const [tunnelRangeMs, setTunnelRangeMs] = useState(60 * 60 * 1000);

  // --- Load tunnel list ---
  const loadTunnels = useCallback(async (options?: { silent?: boolean }) => {
    const silent = options?.silent ?? false;

    if (!silent) setTunnelsLoading(true);
    try {
      const response = await getMonitorTunnels();

      if (response.code === 0 && response.data) {
        setAccessDenied(null);
        setTunnelsError(null);
        setTunnels(response.data);

        return;
      }
      if (response.code === 403) {
        setAccessDenied(response.msg || "暂无监控权限，请联系管理员授权");
        setTunnelsError(null);
        setTunnels([]);

        return;
      }
      setTunnelsError(response.msg || "加载隧道列表失败");
      if (!silent) toast.error(response.msg || "加载隧道列表失败");
    } catch {
      if (!silent) {
        setTunnelsError("加载隧道列表失败");
        toast.error("加载隧道列表失败");
      }
    } finally {
      if (!silent) setTunnelsLoading(false);
    }
  }, []);

  const loadTunnelQualityConfig = useCallback(async () => {
    const [enabledResponse, intervalResponse] = await Promise.all([
      getConfigByName(MONITOR_TUNNEL_QUALITY_ENABLED_CONFIG_KEY).catch(
        () => null,
      ),
      getConfigByName(TUNNEL_QUALITY_INTERVAL_CONFIG_KEY).catch(() => null),
    ]);

    setMonitorTunnelQualityEnabled(
      typeof enabledResponse?.data?.value === "string"
        ? enabledResponse.data.value === "true"
        : true,
    );
    setTunnelQualityIntervalSec(
      parseTunnelQualityIntervalSeconds(intervalResponse?.data?.value),
    );
  }, []);

  useEffect(() => {
    void loadTunnels();
    void loadTunnelQualityConfig();
  }, [loadTunnelQualityConfig, loadTunnels]);

  useEffect(() => {
    const timer = window.setInterval(() => {
      void loadTunnels({ silent: true });
    }, 60_000);

    return () => window.clearInterval(timer);
  }, [loadTunnels]);

  useEffect(() => {
    const handleMonitorTunnelQualityEnabledChanged = (event: Event) => {
      const detail = (
        event as CustomEvent<{ enabled?: boolean; intervalSec?: number }>
      ).detail;
      const enabled = detail?.enabled;
      const intervalSec = detail?.intervalSec;

      if (typeof enabled === "boolean") {
        setMonitorTunnelQualityEnabled(enabled);
        if (!enabled) {
          setQualityLoading(false);
        }
      } else {
        void loadTunnelQualityConfig();
      }
      if (typeof intervalSec === "number") {
        setTunnelQualityIntervalSec(
          parseTunnelQualityIntervalSeconds(String(intervalSec)),
        );
      }
    };

    window.addEventListener(
      MONITOR_TUNNEL_QUALITY_ENABLED_EVENT,
      handleMonitorTunnelQualityEnabledChanged as EventListener,
    );

    return () => {
      window.removeEventListener(
        MONITOR_TUNNEL_QUALITY_ENABLED_EVENT,
        handleMonitorTunnelQualityEnabledChanged as EventListener,
      );
    };
  }, [loadTunnelQualityConfig]);

  useEffect(() => {
    if (tunnels.length > 0 && !initialHistoryFetched.current) {
      initialHistoryFetched.current = true;
      const fetchHistory = async () => {
        const end = Date.now();
        // Fetch last 5 minutes (about 30 points)
        const start = end - 5 * 60 * 1000;

        const promises = tunnels.map((t) =>
          getMonitorTunnelQualityHistory(t.id, start, end)
            .then((res) => {
              if (res.code === 0 && res.data) {
                return { id: t.id, data: res.data };
              }

              return { id: t.id, data: [] };
            })
            .catch(() => ({ id: t.id, data: [] })),
        );

        const results = await Promise.all(promises);

        setQualityHistoryMap((prev) => {
          const nextMap = { ...prev };

          results.forEach((r) => {
            const existing = nextMap[r.id] || [];
            const merged = [...r.data, ...existing].sort(
              (a, b) => a.timestamp - b.timestamp,
            );
            const unique: TunnelQualityApiItem[] = [];

            for (const item of merged) {
              if (
                unique.length === 0 ||
                unique[unique.length - 1].timestamp !== item.timestamp
              ) {
                unique.push(item);
              }
            }
            nextMap[r.id] = unique.slice(-UPTIME_KUMA_BARS_COUNT);
          });

          return nextMap;
        });
      };

      void fetchHistory();
    }
  }, [tunnels]);

  // --- Load quality snapshots using the configured probe interval ---
  const loadQuality = useCallback(async (options?: { silent?: boolean }) => {
    const silent = options?.silent ?? false;

    if (!silent) setQualityLoading(true);
    try {
      const response = await getMonitorTunnelQuality();

      if (response.code === 0 && Array.isArray(response.data)) {
        const map: Record<number, TunnelQualityApiItem> = {};

        for (const q of response.data) {
          map[q.tunnelId] = q;
        }
        setQualityMap(map);

        // Accumulate locally
        setQualityHistoryMap((prev) => {
          const nextMap = { ...prev };

          for (const q of response.data) {
            const currentArr = nextMap[q.tunnelId] || [];
            const lastItem =
              currentArr.length > 0 ? currentArr[currentArr.length - 1] : null;

            if (!lastItem || lastItem.timestamp !== q.timestamp) {
              nextMap[q.tunnelId] = [...currentArr, q].slice(
                -UPTIME_KUMA_BARS_COUNT,
              );
            }
          }

          return nextMap;
        });
      }
    } catch {
      // Silently ignore quality load failures
    } finally {
      if (!silent) setQualityLoading(false);
    }
  }, []);

  useEffect(() => {
    if (!monitorTunnelQualityEnabled) {
      return;
    }

    void loadQuality();
  }, [loadQuality, monitorTunnelQualityEnabled]);

  useEffect(() => {
    if (!monitorTunnelQualityEnabled) {
      if (qualityTimerRef.current) {
        window.clearInterval(qualityTimerRef.current);
        qualityTimerRef.current = null;
      }

      return;
    }

    qualityTimerRef.current = window.setInterval(() => {
      void loadQuality({ silent: true });
    }, tunnelQualityIntervalSec * 1000);

    return () => {
      if (qualityTimerRef.current) {
        window.clearInterval(qualityTimerRef.current);
        qualityTimerRef.current = null;
      }
    };
  }, [loadQuality, monitorTunnelQualityEnabled, tunnelQualityIntervalSec]);

  // --- Load quality history for detail chart ---
  const loadQualityHistory = useCallback(
    async (tunnelId: number, options?: { silent?: boolean }) => {
      const silent = options?.silent ?? false;

      if (!silent) setQualityHistoryLoading(true);
      try {
        const end = Date.now();
        const start = end - qualityRangeMs;
        const response = await getMonitorTunnelQualityHistory(
          tunnelId,
          start,
          end,
        );

        if (response.code === 0 && Array.isArray(response.data)) {
          setQualityHistoryError(null);
          setQualityHistory(response.data);

          return;
        }
        if (response.code === 403) {
          setAccessDenied(response.msg || "暂无监控权限");

          return;
        }
        setQualityHistoryError(response.msg || "加载质量历史失败");
        if (!silent) toast.error(response.msg || "加载质量历史失败");
      } catch {
        if (!silent) {
          setQualityHistoryError("加载质量历史失败");
        }
      } finally {
        if (!silent) setQualityHistoryLoading(false);
      }
    },
    [qualityRangeMs],
  );

  // --- Load tunnel traffic metrics for detail chart ---
  const loadTunnelMetrics = useCallback(
    async (tunnelId: number, options?: { silent?: boolean }) => {
      const silent = options?.silent ?? false;

      if (!silent) setTunnelMetricsLoading(true);
      try {
        const end = Date.now();
        const start = end - tunnelRangeMs;
        const response = await getTunnelMetrics(tunnelId, start, end);

        if (response.code === 0 && Array.isArray(response.data)) {
          setTunnelMetricsError(null);
          const ordered = [...response.data].sort(
            (a, b) => a.timestamp - b.timestamp,
          );

          setTunnelMetrics(ordered);

          return;
        }
        setTunnelMetricsError(response.msg || "加载流量数据失败");
      } catch {
        if (!silent) setTunnelMetricsError("加载流量数据失败");
      } finally {
        if (!silent) setTunnelMetricsLoading(false);
      }
    },
    [tunnelRangeMs],
  );

  useEffect(() => {
    if (detailTunnelId) {
      void loadTunnelMetrics(detailTunnelId);
      if (monitorTunnelQualityEnabled) {
        void loadQualityHistory(detailTunnelId);
      }
    }
  }, [
    detailTunnelId,
    loadQualityHistory,
    loadTunnelMetrics,
    monitorTunnelQualityEnabled,
  ]);

  // Auto-refresh detail charts
  useEffect(() => {
    if (!detailTunnelId) return;
    const timer = window.setInterval(() => {
      if (monitorTunnelQualityEnabled) {
        void loadQualityHistory(detailTunnelId, { silent: true });
      }
      void loadTunnelMetrics(detailTunnelId, { silent: true });
    }, 30_000);

    return () => window.clearInterval(timer);
  }, [
    detailTunnelId,
    loadQualityHistory,
    loadTunnelMetrics,
    monitorTunnelQualityEnabled,
  ]);

  // Memoize chart data so React.memo sub-components see stable references
  const qualityChartData = useMemo(
    () =>
      qualityHistory.map((q) => ({
        time: formatTimestamp(q.timestamp, qualityRangeMs),
        entryToExit: q.entryToExitLatency >= 0 ? q.entryToExitLatency : null,
        exitToBing: q.exitToBingLatency >= 0 ? q.exitToBingLatency : null,
        entryToExitLoss: q.entryToExitLoss,
        exitToBingLoss: q.exitToBingLoss,
      })),
    [qualityHistory, qualityRangeMs],
  );

  const tunnelChartData = useMemo(
    () =>
      tunnelMetrics.map((m) => ({
        time: formatTimestamp(m.timestamp, tunnelRangeMs),
        bytesIn: m.bytesIn,
        bytesOut: m.bytesOut,
        connections: m.connections,
      })),
    [tunnelMetrics, tunnelRangeMs],
  );

  const detailTunnel =
    detailTunnelId != null
      ? tunnels.find((t) => t.id === detailTunnelId)
      : null;

  // Aggregate stats
  const tunnelStats = useMemo(() => {
    const enabled = tunnels.filter((t) => t.status === 1).length;

    return { total: tunnels.length, enabled };
  }, [tunnels]);

  // Last quality update timestamp
  const lastQualityUpdate = useMemo(() => {
    let latest = 0;

    for (const q of Object.values(qualityMap)) {
      if (q.timestamp > latest) latest = q.timestamp;
    }

    return latest > 0 ? new Date(latest).toLocaleTimeString("zh-CN") : null;
  }, [qualityMap]);

  if (accessDenied) {
    return (
      <EmptyStateCard
        description={
          <>
            {accessDenied}
            <br />
            如需使用监控功能，请联系管理员在用户页面授予监控权限。
          </>
        }
        icon={<Activity size={20} />}
        title="暂无监控权限"
      />
    );
  }

  if (detailTunnelId && detailTunnel) {
    const quality = qualityMap[detailTunnelId];
    const latencyCell = (label: string, value?: number) => (
      <KpiCell
        label={label}
        unit={value !== undefined && value >= 0 ? "ms" : undefined}
        value={
          qualityLoading ? (
            <Loader size={14} />
          ) : (
            <span className={latencyTone(value)}>
              {value === undefined || value < 0 ? "—" : value.toFixed(0)}
            </span>
          )
        }
      />
    );
    const lossCell = (label: string, value?: number) => (
      <KpiCell
        label={label}
        unit={value !== undefined ? "%" : undefined}
        value={
          <span className={(value ?? 0) > 0 ? "text-warning-ink" : undefined}>
            {value === undefined ? "—" : value.toFixed(1)}
          </span>
        }
      />
    );

    return (
      <div className="space-y-3">
        <div className="mon-detail-head">
          <MantineTooltip label="返回隧道列表">
            <ActionIcon
              aria-label="返回隧道列表"
              color="gray"
              size={32}
              variant="default"
              onClick={() => {
                setDetailTunnelId(null);
                setQualityHistory([]);
                setTunnelMetrics([]);
              }}
            >
              <ArrowLeft size={16} />
            </ActionIcon>
          </MantineTooltip>
          <div className="flex min-w-0 items-center gap-2">
            <LineBadge
              muted={detailTunnel.status !== 1}
              tunnelId={detailTunnel.id}
            />
            <h2 className="mon-detail-title">{detailTunnel.name}</h2>
            <span
              className="status-dot"
              data-tone={detailTunnel.status === 1 ? "success" : "danger"}
            >
              {detailTunnel.status === 1 ? "启用" : "禁用"}
            </span>
          </div>
        </div>

        <KpiStrip columns={4} label="当前质量">
          {latencyCell("入口 → 出口延迟", quality?.entryToExitLatency)}
          {latencyCell("出口 → 测试目标延迟", quality?.exitToBingLatency)}
          {lossCell("入口 → 出口丢包", quality?.entryToExitLoss)}
          {lossCell("出口 → 测试目标丢包", quality?.exitToBingLoss)}
        </KpiStrip>

        {/* Auto-probe status */}
        <div className="flex flex-wrap items-center gap-x-2 gap-y-1 text-xs text-default-500">
          {monitorTunnelQualityEnabled ? (
            <>
              <LiveDot />
              <span>{`自动探测中（${tunnelQualityIntervalLabel(tunnelQualityIntervalSec)}测试）`}</span>
            </>
          ) : (
            <>
              <WifiOff className="h-3.5 w-3.5 text-warning" />
              <span>实时隧道质量检测已关闭</span>
            </>
          )}
          <span className="text-default-400">
            · 测试目标: {probeTargetLabel(quality)}
          </span>
          {quality?.timestamp && (
            <span className="text-default-400">
              · 最近更新:{" "}
              {new Date(quality.timestamp).toLocaleTimeString("zh-CN")}
            </span>
          )}
          {quality?.errorMessage && (
            <span className="text-danger-ink">{quality.errorMessage}</span>
          )}
        </div>

        {/* ====== Chain Topology ====== */}
        {monitorTunnelQualityEnabled && quality?.chainDetails && (
          <ForwardingChainTopology hopsStr={quality.chainDetails} />
        )}

        {/* ====== Quality History Chart — isolated with React.memo ====== */}
        <QualityChartCard
          data={qualityChartData}
          error={qualityHistoryError}
          loading={qualityHistoryLoading}
          rangeMs={qualityRangeMs}
          tunnelId={detailTunnelId}
          onRangeChange={setQualityRangeMs}
          onRefresh={loadQualityHistory}
        />

        {/* ====== Traffic Chart — isolated with React.memo ====== */}
        <TrafficChartCard
          data={tunnelChartData}
          error={tunnelMetricsError}
          loading={tunnelMetricsLoading}
          rangeMs={tunnelRangeMs}
          tunnelId={detailTunnelId}
          onRangeChange={setTunnelRangeMs}
          onRefresh={loadTunnelMetrics}
        />
      </div>
    );
  }

  const probeTime = (quality?: TunnelQualityApiItem) => {
    if (quality?.errorMessage) {
      return (
        <span className="truncate text-danger-ink" title={quality.errorMessage}>
          {quality.errorMessage}
        </span>
      );
    }
    if (quality?.timestamp) {
      return new Date(quality.timestamp).toLocaleTimeString("zh-CN");
    }

    return monitorTunnelQualityEnabled ? "等待探测" : "实时检测已关闭";
  };

  return (
    <div className="space-y-3">
      <div className="mon-statusline">
        {monitorTunnelQualityEnabled ? (
          <span className="status-dot" data-tone="success">
            {tunnelQualityIntervalLabel(tunnelQualityIntervalSec)}探测
          </span>
        ) : (
          <span className="status-dot" data-tone="warning">
            实时质量检测已关闭
          </span>
        )}
        <span>
          启用{" "}
          <b>
            {tunnelStats.enabled}/{tunnelStats.total}
          </b>
        </span>
        {lastQualityUpdate && <span>更新于 {lastQualityUpdate}</span>}
        <Button
          className="ml-auto"
          leftSection={<RefreshCw size={13} />}
          loading={tunnelsLoading}
          size="xs"
          variant="default"
          onClick={() => loadTunnels()}
        >
          刷新
        </Button>
      </div>

      {tunnelsError ? (
        <Card className="px-4 py-3 text-sm text-default-600">
          {tunnelsError}
        </Card>
      ) : null}

      {tunnels.length === 0 ? (
        !tunnelsLoading &&
        !tunnelsError && (
          <EmptyStateCard
            description="添加隧道后，这里会显示每一段的延迟与丢包。"
            icon={<Activity size={20} />}
            title="还没有隧道"
            tone="default"
          />
        )
      ) : viewMode === "grid" ? (
        <div className="mon-matrix">
          {tunnels.map((tunnel) => {
            const quality = qualityMap[tunnel.id];
            const isEnabled = tunnel.status === 1;

            return (
              <button
                key={tunnel.id}
                className="mon-tile native-glass"
                type="button"
                onClick={() => setDetailTunnelId(tunnel.id)}
              >
                <div className="mon-tile-head">
                  <LineBadge muted={!isEnabled} tunnelId={tunnel.id} />
                  <span className="mon-tile-name">{tunnel.name}</span>
                  <span
                    className="status-dot mon-tile-sub"
                    data-tone={isEnabled ? "success" : "warning"}
                  >
                    {isEnabled ? "启用" : "停用"}
                  </span>
                </div>
                <div className="mon-quality">
                  <span className="mon-quality-label">入口 → 出口</span>
                  <span
                    className="mon-quality-label"
                    title={`测试目标 ${probeTargetLabel(quality)}`}
                  >
                    出口 → 测试目标
                  </span>
                  <LatencyValue value={quality?.entryToExitLatency} />
                  <LatencyValue value={quality?.exitToBingLatency} />
                  <UptimeHistoryBar
                    history={qualityHistoryMap[tunnel.id]}
                    type="entryToExit"
                  />
                  <UptimeHistoryBar
                    history={qualityHistoryMap[tunnel.id]}
                    type="exitToBing"
                  />
                </div>
                <div className="mon-tile-foot">
                  <span className="min-w-0 truncate">
                    {probeTargetLabel(quality)}
                  </span>
                  {probeTime(quality)}
                </div>
              </button>
            );
          })}
        </div>
      ) : (
        <Card className="w-full overflow-hidden">
          <div className="app-table-scroll">
            <Table aria-label="隧道列表" className="app-table">
              <Table.Thead>
                <Table.Tr>
                  <Table.Th>隧道</Table.Th>
                  <Table.Th>入口 → 出口</Table.Th>
                  <Table.Th>出口 → 测试目标</Table.Th>
                  <Table.Th>更新时间</Table.Th>
                </Table.Tr>
              </Table.Thead>
              <Table.Tbody>
                {tunnels.map((tunnel) => {
                  const quality = qualityMap[tunnel.id];
                  const isEnabled = tunnel.status === 1;

                  return (
                    <Table.Tr
                      key={tunnel.id}
                      className="cursor-pointer"
                      onClick={() => setDetailTunnelId(tunnel.id)}
                    >
                      <Table.Td>
                        <div className="flex items-center gap-2 whitespace-nowrap">
                          <LineBadge muted={!isEnabled} tunnelId={tunnel.id} />
                          <span className="font-medium">{tunnel.name}</span>
                          {!isEnabled && (
                            <span className="status-dot" data-tone="warning">
                              停用
                            </span>
                          )}
                        </div>
                      </Table.Td>
                      <Table.Td>
                        <div className="flex items-center gap-3">
                          <UptimeHistoryBar
                            history={qualityHistoryMap[tunnel.id]}
                            type="entryToExit"
                          />
                          <LatencyValue value={quality?.entryToExitLatency} />
                        </div>
                      </Table.Td>
                      <Table.Td>
                        <div
                          className="flex items-center gap-3"
                          title={`测试目标 ${probeTargetLabel(quality)}`}
                        >
                          <UptimeHistoryBar
                            history={qualityHistoryMap[tunnel.id]}
                            type="exitToBing"
                          />
                          <LatencyValue value={quality?.exitToBingLatency} />
                        </div>
                      </Table.Td>
                      <Table.Td className="whitespace-nowrap text-xs text-default-500">
                        {probeTime(quality)}
                      </Table.Td>
                    </Table.Tr>
                  );
                })}
              </Table.Tbody>
            </Table>
          </div>
        </Card>
      )}
    </div>
  );
}
