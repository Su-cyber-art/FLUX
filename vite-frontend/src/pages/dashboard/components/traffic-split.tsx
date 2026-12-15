import { RingProgress } from "@mantine/core";
import { ArrowDownLeft, ArrowUpRight } from "lucide-react";

import { Card } from "@/components/ui/card";
import { formatTraffic } from "@/utils/traffic";

export function TrafficSplit({
  incoming,
  outgoing,
}: {
  incoming: number;
  outgoing: number;
}) {
  const total = incoming + outgoing;
  const inbound = total ? (incoming / total) * 100 : 0;
  const amounts = [
    {
      label: "入站",
      bytes: incoming,
      value: inbound,
      color: "var(--native-glow)",
      icon: ArrowDownLeft,
    },
    {
      label: "出站",
      bytes: outgoing,
      value: total ? 100 - inbound : 0,
      color: "var(--native-compare)",
      icon: ArrowUpRight,
    },
  ];

  return (
    <Card className="dash-panel dash-split">
      <div className="dash-panel-head">
        <h2 className="dash-panel-title">流量分布</h2>
        <span className="dash-panel-desc">本周期</span>
      </div>
      <div className="dash-split-body">
        <RingProgress
          aria-hidden
          label={
            <div className="dash-ring-value">
              <span>总流量</span>
              <strong>{formatTraffic(total)}</strong>
            </div>
          }
          rootColor="var(--native-well)"
          sections={amounts.map(({ value, color }) => ({ value, color }))}
          size={164}
          thickness={15}
        />
        <dl className="dash-split-key">
          {amounts.map(({ label, bytes, value, color, icon: Icon }) => (
            <div key={label}>
              <dt>
                <Icon aria-hidden color={color} size={17} strokeWidth={2.5} />
                {label}
              </dt>
              <dd>{formatTraffic(bytes)}</dd>
              <dd>{total ? value.toFixed(1) + "%" : "—"}</dd>
            </div>
          ))}
        </dl>
      </div>
    </Card>
  );
}
