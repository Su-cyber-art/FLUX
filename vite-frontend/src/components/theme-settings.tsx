import {
  ActionIcon,
  Group,
  Menu,
  SegmentedControl,
  Select,
} from "@mantine/core";
import { Check, Moon, Sun, SunMoon } from "lucide-react";

import { ACCENTS, useThemeContext, type ThemeMode } from "@/themes/context";

const modes = {
  system: { label: "跟随系统", icon: SunMoon },
  light: { label: "浅色", icon: Sun },
  dark: { label: "深色", icon: Moon },
};
const modeKeys = Object.keys(modes) as ThemeMode[];

export function ThemeModeMenu() {
  const { mode, setMode } = useThemeContext();
  const { label, icon: CurrentIcon } = modes[mode];

  return (
    <Menu position="bottom-end" width={156}>
      <Menu.Target>
        <ActionIcon
          aria-label={`显示模式，当前${label}`}
          className="app-toolbar-circle"
          title={`显示模式，当前${label}`}
          variant="default"
        >
          <CurrentIcon aria-hidden size={17} />
        </ActionIcon>
      </Menu.Target>
      <Menu.Dropdown>
        {modeKeys.map((value) => {
          const { label, icon: Icon } = modes[value];

          return (
            <Menu.Item
              key={value}
              aria-current={mode === value || undefined}
              leftSection={<Icon aria-hidden size={15} />}
              rightSection={mode === value && <Check aria-hidden size={14} />}
              onClick={(event) =>
                setMode(value, { x: event.clientX, y: event.clientY })
              }
            >
              {label}
            </Menu.Item>
          );
        })}
      </Menu.Dropdown>
    </Menu>
  );
}

/** Appearance rows for the settings page; preferences live in this browser. */
export function ThemeSettings() {
  const { mode, accent, setMode, setAccent } = useThemeContext();

  return (
    <>
      <div className="settings-row">
        <div className="settings-row-text">
          <p className="settings-row-label">显示模式</p>
          <p className="settings-row-desc">
            选择「跟随系统」后，界面会随设备自动切换浅色和深色。
          </p>
        </div>
        <div className="settings-row-control">
          <SegmentedControl
            aria-label="显示模式"
            data={modeKeys.map((value) => {
              const { label, icon: Icon } = modes[value];

              return {
                value,
                label: (
                  <Group gap={6} wrap="nowrap">
                    <Icon aria-hidden size={13} />
                    {label}
                  </Group>
                ),
              };
            })}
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
            用于按钮、选中状态和进度条，不影响隧道的线路色。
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
