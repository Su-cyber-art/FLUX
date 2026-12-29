import type {
  DashboardForward,
  DashboardUserInfo,
} from "@/pages/dashboard/use-dashboard-data";

import { usageTone } from "@/components/ui/shared";
import {
  UNLIMITED,
  formatCount,
  formatExpiryDate,
  formatResetTime,
  getExpiryStatus,
  isUnlimitedFlow,
  usagePercent,
} from "@/pages/dashboard/format";
import {
  flowLimitBytes,
  formatFlowLimit,
  formatTraffic,
} from "@/utils/traffic";

/** Quota bar split by direction: inbound, outbound, then what is left. */
function CapacityBar({
  incoming,
  outgoing,
  limit,
}: {
  incoming: number;
  outgoing: number;
  /** Quota in bytes; 0 when unlimited, which leaves only the in/out split. */
  limit: number;
}) {
  const used = incoming + outgoing;
  const total = Math.max(limit, used) || 1;
  const segments = [
    { key: "in", bytes: incoming },
    { key: "out", bytes: outgoing },
  ].filter((segment) => segment.bytes > 0);

  return (
    <div
      aria-label={`入站 ${formatTraffic(incoming)}，出站 ${formatTraffic(outgoing)}`}
      className="dash-capacity"
      role="img"
    >
      {segments.map(({ key, bytes }) => (
        <span
          key={key}
          data-dir={key}
          style={{ width: `${(bytes / total) * 100}%` }}
        />
      ))}
    </div>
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
  const incoming = userInfo.inFlow || 0;
  const outgoing = userInfo.outFlow || 0;
  const used = incoming + outgoing;
  const unlimited = isUnlimitedFlow(userInfo.flow, userInfo.flowMiB);
  const limit = unlimited
    ? 0
    : flowLimitBytes(userInfo.flow || 0, userInfo.flowMiB);
  const percent = unlimited ? 0 : usagePercent(used, limit);
  const tunnelCount = new Set(forwardList.map((forward) => forward.tunnelId))
    .size;
  const resetText = formatResetTime(userInfo.flowResetTime);
  const resetNote =
    resetText === "不重置" || !resetText
      ? "流量不自动重置"
      : `每月 ${userInfo.flowResetTime} 日重置（${resetText.replace("重置", "")}）`;
  const accountExpiry = getExpiryStatus(userInfo.expTime);
  const [amount, unit] = formatTraffic(used).split(" ");
  const share = (bytes: number) =>
    used > 0 ? `${((bytes / used) * 100).toFixed(1)}%` : "—";

  return (
    <section aria-label="账户概览" className="dash-summary">
      <div className="dash-usage app-surface">
        <div className="dash-usage-head">
          <p className="dash-eyebrow">本周期已用流量</p>
          <p className="dash-figure">
            {amount}
            <span>{unit}</span>
          </p>
          <div className="dash-usage-quota">
            <p>
              {unlimited ? (
                "流量不限"
              ) : (
                <>
                  <b data-tone={usageTone(percent)}>{percent.toFixed(1)}%</b>
                  {" / "}
                  {formatFlowLimit(userInfo.flow, userInfo.flowMiB)}
                </>
              )}
            </p>
            <small>{resetNote}</small>
          </div>
        </div>
        <CapacityBar incoming={incoming} limit={limit} outgoing={outgoing} />
        <dl className="dash-legend">
          <div data-dir="in">
            <dt>入站</dt>
            <dd>
              {formatTraffic(incoming)} <small>{share(incoming)}</small>
            </dd>
          </div>
          <div data-dir="out">
            <dt>出站</dt>
            <dd>
              {formatTraffic(outgoing)} <small>{share(outgoing)}</small>
            </dd>
          </div>
          {!unlimited && (
            <div>
              <dt>剩余</dt>
              <dd>{formatTraffic(Math.max(limit - used, 0))}</dd>
            </div>
          )}
        </dl>
      </div>

      <div className="dash-facts app-surface">
        <div>
          <p className="dash-eyebrow">转发规则</p>
          <p className="dash-fact-value">
            {forwardList.length}
            <span>
              {userInfo.num === UNLIMITED
                ? "条，不限"
                : `/ ${formatCount(userInfo.num)} 条`}
            </span>
          </p>
          <p className="dash-fact-note">
            {forwardList.length > 0
              ? `分布在 ${tunnelCount} 条隧道`
              : "还没有转发规则"}
          </p>
        </div>
        <div>
          <p className="dash-eyebrow">账户有效期</p>
          <p className="dash-fact-value">
            {formatExpiryDate(userInfo.expTime)}
          </p>
          <p className="dash-fact-note">
            <span className="status-dot" data-tone={accountExpiry.tone}>
              {accountExpiry.text}
            </span>
            <span>{isAdmin ? "管理员" : "成员"}</span>
          </p>
        </div>
      </div>
    </section>
  );
}
