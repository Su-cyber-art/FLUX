import type {
  DashboardUserInfo,
  DashboardForward,
} from "@/pages/dashboard/use-dashboard-data";

import { Activity, ArrowLeftRight, CalendarDays } from "lucide-react";

import { FlowLines } from "@/components/flow-lines";
import { KpiCell } from "@/components/stat-card";
import { UsageBar } from "@/components/usage-meter";
import {
  UNLIMITED,
  formatCount,
  formatExpiryDate,
  formatResetTime,
  getExpiryStatus,
  isUnlimitedFlow,
  usagePercent,
  usageTone,
} from "@/pages/dashboard/format";
import { cn } from "@/lib/utils";
import {
  flowLimitBytes,
  formatFlowLimit,
  formatTraffic,
} from "@/utils/traffic";

/** Usage percentage beside a KPI label, tinted only once it needs attention. */
function UsagePercent({
  percent,
  digits,
}: {
  percent: number;
  digits: number;
}) {
  const tone = usageTone(percent);

  return (
    <span
      className={cn(
        tone === "danger" && "text-danger-ink",
        tone === "warning" && "text-warning-ink",
        tone === "primary" && "text-default-500",
      )}
    >
      {percent.toFixed(digits)}%
    </span>
  );
}

export function AccountSummary({
  userInfo,
  forwardList,
  isAdmin,
}: {
  userInfo: DashboardUserInfo;
  forwardList: DashboardForward[];
  isAdmin: boolean;
}) {
  // 后端已按计费类型处理流量，前端直接使用入站+出站总和
  const usedFlow = (userInfo.inFlow || 0) + (userInfo.outFlow || 0);
  const flowUnlimited = isUnlimitedFlow(userInfo.flow, userInfo.flowMiB);
  const flowPercent = flowUnlimited
    ? 0
    : usagePercent(
        usedFlow,
        flowLimitBytes(userInfo.flow || 0, userInfo.flowMiB),
      );
  const forwardUnlimited = userInfo.num === UNLIMITED;
  const forwardPercent = forwardUnlimited
    ? 0
    : usagePercent(forwardList.length, userInfo.num || 0);
  const tunnelCount = new Set(forwardList.map((forward) => forward.tunnelId))
    .size;
  const resetText = formatResetTime(userInfo.flowResetTime);
  const accountExpiry = getExpiryStatus(userInfo.expTime);
  const [trafficAmount, trafficUnit] = formatTraffic(usedFlow).split(" ");
  const resetNote =
    resetText === "不重置" || !resetText
      ? "流量不自动重置"
      : `每月 ${userInfo.flowResetTime} 日重置 · ${resetText}`;

  return (
    <section aria-label="账户概览" className="dash-summary">
      <div className="dash-hero native-glass">
        <FlowLines />
        <div className="kpi-label">
          <Activity aria-hidden size={16} /> 本周期已用流量
          {!flowUnlimited && (
            <span className="kpi-label-aside">
              <UsagePercent digits={1} percent={flowPercent} />
            </span>
          )}
        </div>
        <p className="dash-hero-figure">
          {trafficAmount}
          <span>{trafficUnit}</span>
        </p>
        {!flowUnlimited && (
          <UsageBar label="已用流量占配额比例" percent={flowPercent} />
        )}
        <p className="dash-hero-note">
          {flowUnlimited
            ? "流量不限"
            : `配额 ${formatFlowLimit(userInfo.flow, userInfo.flowMiB)}`}{" "}
          · {resetNote}
        </p>
      </div>
      <KpiCell
        aside={
          !forwardUnlimited && (
            <UsagePercent digits={0} percent={forwardPercent} />
          )
        }
        caption={
          forwardList.length > 0
            ? `分布在 ${tunnelCount} 条隧道`
            : "还没有转发规则"
        }
        label={
          <>
            <ArrowLeftRight aria-hidden size={16} />
            转发规则
          </>
        }
        meter={
          <UsageBar
            label="规则配额用量"
            percent={forwardPercent}
            unlimited={forwardUnlimited}
          />
        }
        unit={forwardUnlimited ? "无限制" : `/ ${formatCount(userInfo.num)}`}
        value={forwardList.length}
      />
      <KpiCell
        caption={
          <>
            <span className="status-dot" data-tone={accountExpiry.tone}>
              {accountExpiry.text}
            </span>
            <span>{isAdmin ? "管理员账户" : "成员账户"}</span>
          </>
        }
        className="dash-expiry-tile"
        label={
          <>
            <CalendarDays aria-hidden size={16} />
            账户有效期
          </>
        }
        value={formatExpiryDate(userInfo.expTime)}
      />
    </section>
  );
}
