import { Button, Menu } from "@mantine/core";
import { ArrowDownUp, ChevronDown, Download, Upload } from "lucide-react";

import {
  type Forward,
  getForwardDisplayFlow,
} from "@/pages/forward/presentation";
import { formatTraffic } from "@/utils/traffic";

export function ForwardTransferMenu({
  loading,
  onImport,
  onExport,
}: {
  loading: boolean;
  onImport: () => void;
  onExport: () => void;
}) {
  return (
    <Menu withinPortal position="bottom-end" shadow="md" width={160}>
      <Menu.Target>
        <Button
          aria-label="导入或导出规则"
          leftSection={<ArrowDownUp size={15} />}
          loading={loading}
          rightSection={<ChevronDown size={14} />}
          variant="default"
        >
          <span className="hidden sm:inline">导入 / 导出</span>
        </Button>
      </Menu.Target>
      <Menu.Dropdown>
        <Menu.Item leftSection={<Upload size={14} />} onClick={onImport}>
          导入规则
        </Menu.Item>
        <Menu.Item leftSection={<Download size={14} />} onClick={onExport}>
          导出规则
        </Menu.Item>
      </Menu.Dropdown>
    </Menu>
  );
}

export function ForwardSummary({
  items,
  total,
}: {
  items: Forward[];
  total: number;
}) {
  const runningCount = items.filter((forward) => forward.serviceRunning).length;
  const totalFlow = items.reduce(
    (sum, forward) => sum + getForwardDisplayFlow(forward),
    0,
  );

  return (
    <div className="page-summary">
      <span>
        共 <span className="font-semibold text-foreground">{items.length}</span>{" "}
        条规则
        {items.length !== total && `（已筛选，全部 ${total} 条）`}
      </span>
      <span className="status-dot" data-tone="success">
        运行中 {runningCount}
      </span>
      <span className="status-dot">未运行 {items.length - runningCount}</span>
      <span>
        累计流量{" "}
        <span className="font-medium text-foreground">
          {formatTraffic(totalFlow)}
        </span>
      </span>
    </div>
  );
}
