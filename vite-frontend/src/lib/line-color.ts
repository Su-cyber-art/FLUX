import type { CSSProperties } from "react";

const LINE_COUNT = 8;

/**
 * Exposes a tunnel's line color as `--line`. The color follows the tunnel ID, so
 * a tunnel looks the same on every page no matter how lists are sorted.
 */
export const lineStyle = (tunnelId?: number | null): CSSProperties =>
  ({
    "--line":
      tunnelId && tunnelId > 0
        ? `var(--line-${((tunnelId - 1) % LINE_COUNT) + 1})`
        : "var(--native-ink-3)",
  }) as CSSProperties;
