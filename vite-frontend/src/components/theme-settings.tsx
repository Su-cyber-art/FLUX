import { Group, SegmentedControl, Select } from "@mantine/core";
import { Monitor, Moon, Sun } from "lucide-react";

import { ACCENTS, useThemeContext, type ThemeMode } from "@/themes/context";

/** Appearance rows for the settings page; preferences live in this browser. */
export function ThemeSettings() {
  const { mode, accent, setMode, setAccent } = useThemeContext();

  return (
    <>
      <div className="settings-row">
        <div className="settings-row-text">
          <p className="settings-row-label">显示模式</p>
          <p className="settings-row-desc">偏好保存在当前浏览器。</p>
        </div>
        <div className="settings-row-control">
          <SegmentedControl
            aria-label="显示模式"
            data={[
              {
                value: "light",
                label: (
                  <Group gap={6} wrap="nowrap">
                    <Sun size={13} />
                    浅色
                  </Group>
                ),
              },
              {
                value: "dark",
                label: (
                  <Group gap={6} wrap="nowrap">
                    <Moon size={13} />
                    深色
                  </Group>
                ),
              },
              {
                value: "system",
                label: (
                  <Group gap={6} wrap="nowrap">
                    <Monitor size={13} />
                    系统
                  </Group>
                ),
              },
            ]}
            size="sm"
            value={mode}
            onChange={(value) => setMode(value as ThemeMode)}
          />
        </div>
      </div>
      <div className="settings-row">
        <div className="settings-row-text">
          <p className="settings-row-label">强调色</p>
          <p className="settings-row-desc">
            默认使用黑白灰，随浅色和深色模式调整。
          </p>
        </div>
        <div className="settings-row-control">
          <Select
            aria-label="强调色"
            data={ACCENTS}
            value={accent}
            onChange={(value) => {
              const choice = ACCENTS.find((item) => item.value === value);

              if (choice) setAccent(choice.value);
            }}
          />
        </div>
      </div>
    </>
  );
}
