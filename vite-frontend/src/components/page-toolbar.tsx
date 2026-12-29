import type { ReactNode } from "react";

import { Badge, Button, SegmentedControl } from "@mantine/core";
import {
  LayoutGrid,
  List,
  SlidersHorizontal,
  SquareCheckBig,
} from "lucide-react";

export type ViewMode = "grid" | "list";

interface FilterControl {
  /** Number of active conditions, shown as a badge. */
  count?: number;
  disabled?: boolean;
  title?: string;
  onOpen: () => void;
  /** Shows a "清空条件" shortcut while conditions are active. */
  onClear?: () => void;
}

interface PrimaryAction {
  /** Verb shown on every screen, e.g. "新增". */
  label: string;
  /** Object appended on wider screens, e.g. "规则" → "新增规则". */
  noun?: string;
  icon: ReactNode;
  onClick: () => void;
}

interface PageToolbarProps {
  /** Segmented tabs that switch the dataset (local/remote, mine/remote…). */
  tabs?: ReactNode;
  search?: ReactNode;
  filter?: FilterControl;
  view?: { value: ViewMode; onChange: (value: ViewMode) => void };
  /** Extra controls placed before the primary action (batch mode, import/export…). */
  actions?: ReactNode;
  primary?: PrimaryAction;
  /** Counts for the current list, e.g. total / online / offline. */
  summary?: ReactNode;
}

/**
 * Shared list-page toolbar. One row on wide screens: tabs, search, filter, view,
 * secondary actions, primary action, with the counts below. On phones the view
 * toggle drops next to the counts and buttons shrink to icons.
 */
export function PageToolbar({
  tabs,
  search,
  filter,
  view,
  actions,
  primary,
  summary,
}: PageToolbarProps) {
  const filterCount = filter?.count ?? 0;

  return (
    <div className="page-toolbar">
      <div className="page-toolbar-row">
        {tabs ? <div className="page-toolbar-tabs">{tabs}</div> : null}
        {search ? <div className="page-toolbar-search">{search}</div> : null}
        {filter ? (
          <>
            <Button
              aria-label="筛选"
              className="toolbar-icon-button"
              disabled={filter.disabled}
              leftSection={<SlidersHorizontal size={15} />}
              rightSection={
                !filter.disabled && filterCount > 0 ? (
                  <Badge size="xs">{filterCount}</Badge>
                ) : undefined
              }
              title={filter.title}
              variant="default"
              onClick={filter.onOpen}
            >
              <span className="toolbar-label">筛选</span>
            </Button>
            {filter.onClear && filterCount > 0 ? (
              <Button
                color="red"
                size="xs"
                variant="subtle"
                onClick={filter.onClear}
              >
                清空条件
              </Button>
            ) : null}
          </>
        ) : null}
        {view ? (
          <div className="page-toolbar-view">
            <ViewModeToggle value={view.value} onChange={view.onChange} />
          </div>
        ) : null}
        {actions}
        {primary ? (
          <Button
            aria-label={`${primary.label}${primary.noun ?? ""}`}
            className="toolbar-icon-button"
            leftSection={primary.icon}
            onClick={primary.onClick}
          >
            <span className="toolbar-label">
              {primary.label}
              {primary.noun}
            </span>
          </Button>
        ) : null}
        {summary ? <div className="page-toolbar-summary">{summary}</div> : null}
      </div>
    </div>
  );
}

export function ViewModeToggle({
  value,
  onChange,
}: {
  value: ViewMode;
  onChange: (value: ViewMode) => void;
}) {
  return (
    <SegmentedControl
      aria-label="显示方式"
      data={[
        {
          value: "grid",
          label: (
            <span className="flex items-center gap-1.5">
              <LayoutGrid aria-hidden size={15} />
              <span className="sr-only">卡片</span>
            </span>
          ),
        },
        {
          value: "list",
          label: (
            <span className="flex items-center gap-1.5">
              <List aria-hidden size={15} />
              <span className="sr-only">列表</span>
            </span>
          ),
        },
      ]}
      size="sm"
      value={value}
      onChange={(next) => onChange(next as ViewMode)}
    />
  );
}

/** Toggles multi-select mode on card/list pages. */
export function BatchModeButton({
  active,
  onToggle,
}: {
  active: boolean;
  onToggle: () => void;
}) {
  return (
    <Button
      aria-label={active ? "完成批量操作" : "批量操作"}
      className="toolbar-icon-button"
      leftSection={<SquareCheckBig size={15} />}
      variant={active ? "light" : "default"}
      onClick={onToggle}
    >
      <span className="toolbar-label">{active ? "完成" : "批量"}</span>
    </Button>
  );
}
