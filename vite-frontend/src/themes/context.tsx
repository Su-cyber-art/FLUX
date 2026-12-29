import {
  createContext,
  useContext,
  useEffect,
  useLayoutEffect,
  useMemo,
  useState,
  type ReactNode,
} from "react";
import { flushSync } from "react-dom";
import {
  Button,
  createTheme,
  MantineProvider,
  type CSSVariablesResolver,
} from "@mantine/core";
import { Info } from "lucide-react";

export type ThemeMode = "light" | "dark" | "system";
export const ACCENTS = [
  { value: "native", label: "银黑" },
  { value: "blue", label: "海蓝" },
  { value: "indigo", label: "靛青" },
  { value: "teal", label: "青翠" },
  { value: "violet", label: "紫罗兰" },
  { value: "grape", label: "莓紫" },
  { value: "orange", label: "琥珀橙" },
] as const;
export type Accent = (typeof ACCENTS)[number]["value"];
interface ThemeState {
  mode: ThemeMode;
  effectiveMode: "light" | "dark";
  accent: Accent;
  /** Pass the triggering pointer position to reveal the new scheme from it. */
  setMode: (mode: ThemeMode, origin?: { x: number; y: number }) => void;
  setAccent: (accent: Accent) => void;
}
const ThemeContext = createContext<ThemeState | null>(null);
const cssVariablesResolver: CSSVariablesResolver = () => {
  const colors: Record<string, string> = {
    "--mantine-color-body": "var(--native-canvas)",
    "--mantine-color-text": "var(--native-ink)",
    "--mantine-color-dimmed": "var(--native-ink-2)",
    "--mantine-color-placeholder": "var(--native-ink-3)",
    "--mantine-color-error": "var(--native-error)",
    "--mantine-color-default": "var(--native-glass-fill)",
    "--mantine-color-default-hover": "var(--native-well)",
    "--mantine-color-default-color": "var(--native-ink)",
    "--mantine-color-default-border": "var(--native-rim)",
    "--mantine-color-anchor": "var(--primary-ink)",
    "--mantine-color-gray-light": "var(--native-well)",
    "--mantine-color-gray-light-hover": "var(--default-soft-hover)",
    "--mantine-color-gray-light-color": "var(--native-ink-2)",
    "--mantine-color-native-filled": "var(--native-tint)",
    "--mantine-color-native-filled-hover":
      "color-mix(in srgb, var(--native-tint) 88%, var(--native-surface))",
    "--mantine-color-native-light": "var(--primary-soft)",
    "--mantine-color-native-light-hover": "var(--primary-soft-hover)",
    "--mantine-color-native-light-color": "var(--primary-ink)",
    "--mantine-color-teal-filled": "var(--native-success)",
    "--mantine-color-teal-light": "var(--success-soft)",
    "--mantine-color-teal-light-hover": "var(--success-soft-hover)",
    "--mantine-color-teal-light-color": "var(--success-ink)",
    "--mantine-color-orange-filled": "var(--warning)",
    "--mantine-color-orange-light": "var(--warning-soft)",
    "--mantine-color-orange-light-hover": "var(--warning-soft-hover)",
    "--mantine-color-orange-light-color": "var(--warning-ink)",
    "--mantine-color-red-filled": "var(--native-error)",
    "--mantine-color-red-light": "var(--danger-soft)",
    "--mantine-color-red-light-hover": "var(--danger-soft-hover)",
    "--mantine-color-red-light-color": "var(--danger-ink)",
    "--mantine-color-cyan-filled": "var(--info)",
    "--mantine-color-cyan-light": "var(--info-soft)",
    "--mantine-color-cyan-light-hover": "var(--info-soft-hover)",
    "--mantine-color-cyan-light-color": "var(--info-ink)",
  };

  return { variables: {}, light: colors, dark: colors };
};
const readMode = (): ThemeMode => {
  const value = localStorage.getItem("flvx:theme");

  return value === "light" || value === "dark" ? value : "system";
};
const readAccent = (): Accent => {
  const value = localStorage.getItem("flvx:accent");

  return ACCENTS.some((item) => item.value === value)
    ? (value as Accent)
    : "native";
};
const prefersReducedMotion = () =>
  window.matchMedia("(prefers-reduced-motion: reduce)").matches;

type ViewTransitionDocument = Document & {
  startViewTransition?: (update: () => void) => { ready: Promise<void> };
};

/**
 * Runs a color-scheme change inside a View Transition so the new scheme grows
 * as a circle from the origin. Browsers without the API just switch instantly.
 */
function revealSchemeChange(
  update: () => void,
  origin?: { x: number; y: number },
) {
  const doc = document as ViewTransitionDocument;

  if (!doc.startViewTransition || prefersReducedMotion()) {
    update();

    return;
  }
  const x = origin?.x ?? window.innerWidth / 2;
  const y = origin?.y ?? 0;
  const radius = Math.hypot(
    Math.max(x, window.innerWidth - x),
    Math.max(y, window.innerHeight - y),
  );
  const transition = doc.startViewTransition(() => flushSync(update));

  transition.ready
    .then(() => {
      document.documentElement.animate(
        {
          clipPath: [
            `circle(0px at ${x}px ${y}px)`,
            `circle(${radius}px at ${x}px ${y}px)`,
          ],
        },
        {
          duration: 520,
          easing: "cubic-bezier(0.22, 1, 0.36, 1)",
          pseudoElement: "::view-transition-new(root)",
        },
      );
    })
    .catch(() => {});
}

export function ThemeProvider({ children }: { children: ReactNode }) {
  const [mode, updateMode] = useState<ThemeMode>(readMode);
  const [accent, updateAccent] = useState<Accent>(readAccent);
  const [systemDark, setSystemDark] = useState(
    () => window.matchMedia("(prefers-color-scheme: dark)").matches,
  );
  const effectiveMode =
    mode === "system" ? (systemDark ? "dark" : "light") : mode;

  useEffect(() => {
    const media = window.matchMedia("(prefers-color-scheme: dark)");
    const syncSystem = () => setSystemDark(media.matches);
    const syncStorage = (event: StorageEvent) => {
      if (event.key === "flvx:theme") updateMode(readMode());
      if (event.key === "flvx:accent") updateAccent(readAccent());
    };

    // A phone may suspend the tab while its scheduled appearance changes.
    syncSystem();
    media.addEventListener("change", syncSystem);
    document.addEventListener("visibilitychange", syncSystem);
    window.addEventListener("pageshow", syncSystem);
    window.addEventListener("storage", syncStorage);

    return () => {
      media.removeEventListener("change", syncSystem);
      document.removeEventListener("visibilitychange", syncSystem);
      window.removeEventListener("pageshow", syncSystem);
      window.removeEventListener("storage", syncStorage);
    };
  }, []);
  // Layout effect so the class flips inside the same frame a view transition captures.
  useLayoutEffect(() => {
    document.documentElement.classList.toggle("dark", effectiveMode === "dark");
    document.documentElement.style.colorScheme = effectiveMode;
    const canvas = getComputedStyle(document.documentElement)
      .getPropertyValue(`--native-canvas-${effectiveMode}`)
      .trim();

    document
      .querySelector('meta[name="theme-color"]')
      ?.setAttribute("content", canvas);
  }, [effectiveMode]);
  useLayoutEffect(() => {
    document.documentElement.toggleAttribute(
      "data-custom-accent",
      accent !== "native",
    );
  }, [accent]);

  const theme = useMemo(
    () =>
      createTheme({
        primaryColor: accent,
        primaryShade: { light: 6, dark: 5 },
        defaultRadius: "md",
        cursorType: "pointer",
        fontFamily: "var(--native-font)",
        fontFamilyMonospace: "var(--native-mono)",
        fontSizes: {
          xs: "var(--native-caption)",
          sm: "var(--native-label)",
          md: "var(--native-body)",
          lg: "var(--native-statement)",
          xl: "1.5rem",
        },
        headings: {
          fontFamily: "var(--native-font)",
          fontWeight: "600",
          sizes: {
            h1: {
              fontSize: "var(--native-title)",
              lineHeight: "1.16",
              fontWeight: "700",
            },
            h2: { fontSize: "var(--native-statement)", lineHeight: "1.3" },
            h3: { fontSize: "var(--native-body)", lineHeight: "1.4" },
            h4: { fontSize: "var(--native-label)", lineHeight: "1.45" },
          },
        },
        radius: {
          xs: "4px",
          sm: "var(--native-radius-ribbon)",
          md: "var(--native-radius-tile)",
          lg: "var(--native-radius-panel)",
          xl: "var(--native-radius-hero)",
        },
        spacing: {
          xs: "8px",
          sm: "12px",
          md: "16px",
          lg: "20px",
          xl: "28px",
        },
        shadows: {
          xs: "var(--native-shadow)",
          sm: "var(--native-shadow)",
          md: "var(--native-floating-shadow)",
          lg: "var(--native-floating-shadow)",
          xl: "var(--native-floating-shadow)",
        },
        colors: {
          native: [
            "#fafafa",
            "#f5f5f5",
            "#e4e4e4",
            "#c9c9c9",
            "#a3a3a3",
            "#767676",
            "#565656",
            "#373737",
            "#202020",
            "#101010",
          ],
          // Keep the user-selectable colors for existing appearance preferences.
          blue: [
            "#eff6ff",
            "#dbeafe",
            "#bfdbfe",
            "#93c5fd",
            "#60a5fa",
            "#3b82f6",
            "#2563eb",
            "#1d4ed8",
            "#1e40af",
            "#1e3a8a",
          ],
          violet: [
            "#f5f3ff",
            "#ede9fe",
            "#ddd6fe",
            "#c4b5fd",
            "#a78bfa",
            "#8b5cf6",
            "#7c3aed",
            "#6d28d9",
            "#5b21b6",
            "#4c1d95",
          ],
          teal: [
            "#ecfdf5",
            "#d1fae5",
            "#a7f3d0",
            "#6ee7b7",
            "#34d399",
            "#10b981",
            "#059669",
            "#047857",
            "#065f46",
            "#064e3b",
          ],
        },
        components: {
          Button: Button.extend({
            defaultProps: { size: "sm", variant: "filled" },
            classNames: (_theme, props) => ({
              root: props.color === "red" ? "app-button-danger" : undefined,
            }),
          }),
          TextInput: { defaultProps: { size: "sm" } },
          PasswordInput: { defaultProps: { size: "sm" } },
          NumberInput: { defaultProps: { size: "sm" } },
          Paper: { defaultProps: { radius: "lg" } },
          Menu: {
            defaultProps: {
              zIndex: 450,
              radius: "md",
              shadow: "lg",
              transitionProps: { transition: "pop", duration: 160 },
            },
          },
          Popover: {
            defaultProps: {
              zIndex: 450,
              radius: "md",
              shadow: "lg",
              transitionProps: { transition: "pop", duration: 160 },
            },
          },
          Combobox: {
            defaultProps: {
              shadow: "lg",
              // Above modals (z-index 300); flip/shift keep long lists on screen.
              zIndex: 450,
              middlewares: { flip: true, shift: { padding: 12 } },
              transitionProps: { transition: "pop", duration: 140 },
            },
          },
          HoverCard: {
            defaultProps: {
              shadow: "lg",
              transitionProps: { transition: "pop", duration: 160 },
            },
          },
          Modal: { defaultProps: { radius: "lg" } },
          Drawer: {
            defaultProps: {
              overlayProps: { backgroundOpacity: 0.35, blur: 3 },
              transitionProps: { duration: 260 },
            },
          },
          Tooltip: {
            defaultProps: {
              withArrow: true,
              arrowSize: 6,
              openDelay: 80,
              transitionProps: { transition: "pop", duration: 140 },
            },
          },
          SegmentedControl: {
            defaultProps: { transitionDuration: 250, size: "sm" },
          },
          Switch: { defaultProps: { withThumbIndicator: false } },
          Progress: {
            defaultProps: { radius: "xl", size: 6, transitionDuration: 400 },
          },
          Notification: { defaultProps: { radius: "lg" } },
          Alert: { defaultProps: { icon: <Info size={18} /> } },
          Badge: {
            defaultProps: { radius: "xl", fw: 500, tt: "none" },
          },
          Select: {
            defaultProps: {
              allowDeselect: false,
              nothingFoundMessage: "没有匹配项",
            },
          },
          MultiSelect: {
            defaultProps: {
              clearable: true,
              clearButtonProps: { "aria-label": "清除选择" },
              nothingFoundMessage: "没有匹配项",
            },
          },
          Table: {
            defaultProps: {
              highlightOnHover: true,
              horizontalSpacing: "md",
              verticalSpacing: 10,
            },
          },
          DateInput: {
            defaultProps: {
              clearable: true,
              placeholder: "选择日期",
              valueFormat: "YYYY-MM-DD",
            },
          },
          Textarea: {
            defaultProps: { autosize: true, minRows: 3, maxRows: 8 },
          },
        },
      }),
    [accent],
  );
  const value: ThemeState = {
    mode,
    effectiveMode,
    accent,
    setMode: (next, origin) => {
      localStorage.setItem("flvx:theme", next);
      const nextEffective =
        next === "system" ? (systemDark ? "dark" : "light") : next;

      if (nextEffective === effectiveMode) updateMode(next);
      else revealSchemeChange(() => updateMode(next), origin);
    },
    setAccent: (next) => {
      localStorage.setItem("flvx:accent", next);
      updateAccent(next);
    },
  };

  return (
    <ThemeContext.Provider value={value}>
      <MantineProvider
        cssVariablesResolver={cssVariablesResolver}
        defaultColorScheme={effectiveMode}
        forceColorScheme={effectiveMode}
        theme={theme}
      >
        {children}
      </MantineProvider>
    </ThemeContext.Provider>
  );
}
export function useThemeContext() {
  const context = useContext(ThemeContext);

  if (!context) throw new Error("ThemeProvider is required");

  return context;
}
