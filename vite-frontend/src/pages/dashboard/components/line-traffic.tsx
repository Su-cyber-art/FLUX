import type { DashboardForward } from "@/pages/dashboard/use-dashboard-data";

import { Card } from "@/components/ui/card";
import { LineBadge } from "@/components/line-badge";
import { lineStyle } from "@/lib/line-color";
import { PanelHead } from "@/pages/dashboard/components/panel";
import { formatTraffic } from "@/utils/traffic";

const VISIBLE_LINES = 6;

/** Rule traffic added up per tunnel, longest bar first. */
export function LineTraffic({ forwards }: { forwards: DashboardForward[] }) {
  const lines = new Map<
    number,
    { id: number; name: string; rules: number; bytes: number }
  >();

  forwards.forEach((forward) => {
    const line = lines.get(forward.tunnelId) ?? {
      id: forward.tunnelId,
      name: forward.tunnelName || "未知隧道",
      rules: 0,
      bytes: 0,
    };

    line.rules += 1;
    line.bytes += (forward.inFlow || 0) + (forward.outFlow || 0);
    lines.set(forward.tunnelId, line);
  });

  const sorted = Array.from(lines.values()).sort((a, b) => b.bytes - a.bytes);
  const visible = sorted.slice(0, VISIBLE_LINES);
  const hidden = sorted.slice(VISIBLE_LINES);
  const max = visible[0]?.bytes || 1;

  return (
    <Card className="dash-panel">
      <PanelHead count={sorted.length} title="各隧道流量" />
      {sorted.length === 0 ? (
        <p className="chart-empty">添加转发规则后，这里按隧道汇总流量</p>
      ) : (
        <ul className="dash-lines">
          {visible.map((line) => (
            <li key={line.id} style={lineStyle(line.id)}>
              <LineBadge tunnelId={line.id} />
              <span className="dash-line-name" title={line.name}>
                {line.name}
              </span>
              <span className="dash-line-rules">{line.rules} 条</span>
              <span className="dash-line-value">
                {formatTraffic(line.bytes)}
              </span>
              <span aria-hidden className="dash-line-bar">
                <span style={{ width: `${(line.bytes / max) * 100}%` }} />
              </span>
            </li>
          ))}
          {hidden.length > 0 && (
            <li className="dash-lines-rest">
              另有 {hidden.length} 条隧道，共{" "}
              {formatTraffic(hidden.reduce((sum, line) => sum + line.bytes, 0))}
            </li>
          )}
        </ul>
      )}
    </Card>
  );
}
