import { Button, Menu } from "@mantine/core";
import { ArrowDownUp, Download, Upload } from "lucide-react";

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
          className="toolbar-icon-button"
          leftSection={<ArrowDownUp size={15} />}
          loading={loading}
          variant="default"
        >
          <span className="toolbar-label">导入 / 导出</span>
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
    <>
      <span>
        <strong>{items.length}</strong> 条规则
        {items.length !== total && `（已筛选，全部 ${total} 条）`}
      </span>
      <span className="status-dot" data-tone="success">
        运行中 {runningCount}
      </span>
      {items.length > runningCount && (
        <span className="status-dot">未运行 {items.length - runningCount}</span>
      )}
      <span>
        流量 <strong>{formatTraffic(totalFlow)}</strong>
      </span>
    </>
  );
}
