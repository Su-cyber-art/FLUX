import * as React from "react";
import { ThemeIcon } from "@mantine/core";

import { type SemanticColor } from "./shared";
export interface IconTileProps {
  children: React.ReactNode;
  className?: string;
  tone?: SemanticColor;
  size?: "sm" | "md" | "lg";
  round?: boolean;
}
/** Leading glyph with a consistent alignment column. */
export function IconTile({
  children,
  className,
  tone = "primary",
  size = "md",
  round,
}: IconTileProps) {
  return (
    <ThemeIcon
      aria-hidden
      className={className}
      data-tone={tone}
      radius={round ? "xl" : "md"}
      size={{ sm: 24, md: 30, lg: 36 }[size]}
      variant="light"
    >
      {children}
    </ThemeIcon>
  );
}
