import { cn } from "@/lib/utils";
import { lineStyle } from "@/lib/line-color";

/** Tunnel ID on its line color, like the number plate of a transit line. */
export function LineBadge({
  tunnelId,
  muted,
  className,
}: {
  tunnelId?: number | null;
  /** Grey plate for disabled tunnels. */
  muted?: boolean;
  className?: string;
}) {
  return (
    <span
      className={cn("line-badge", className)}
      data-muted={muted || undefined}
      style={lineStyle(tunnelId)}
      title={tunnelId ? `隧道 ID ${tunnelId}` : undefined}
    >
      {tunnelId || "–"}
    </span>
  );
}
