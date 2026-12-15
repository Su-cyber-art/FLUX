import {
  Group,
  SegmentedControl,
  Tooltip,
  UnstyledButton,
  ColorSwatch,
} from "@mantine/core";
import { Check, Monitor, Moon, Sun } from "lucide-react";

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
          <p className="settings-row-desc">默认使用 Native 琥珀色。</p>
        </div>
        <div className="settings-row-control">
          <Group aria-label="强调色" gap={4} role="group">
            {ACCENTS.map((item) => {
              const swatch =
                item.value === "native"
                  ? "var(--native-amber)"
                  : `var(--mantine-color-${item.value}-6)`;

              return (
                <Tooltip key={item.value} withArrow label={item.label}>
                  <UnstyledButton
                    aria-label={item.label}
                    aria-pressed={accent === item.value}
                    className="accent-choice"
                    onClick={() => setAccent(item.value)}
                  >
                    <ColorSwatch color={swatch} size={20} withShadow={false}>
                      {accent === item.value && (
                        <Check
                          color={
                            item.value === "native"
                              ? "var(--native-action-ink)"
                              : "white"
                          }
                          size={12}
                        />
                      )}
                    </ColorSwatch>
                  </UnstyledButton>
                </Tooltip>
              );
            })}
          </Group>
        </div>
      </div>
    </>
  );
}
