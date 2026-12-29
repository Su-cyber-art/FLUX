import type { ReactNode } from "react";

import { Link } from "react-router-dom";

import { BrandLogo } from "@/components/brand-logo";
import { RouteMap } from "@/components/route-map";
import { VersionFooter } from "@/components/version-footer";
import { useSiteConfig } from "@/hooks/use-site-config";
import { useWebViewMode } from "@/hooks/useWebViewMode";
import { ThemeModeMenu } from "@/components/theme-settings";

/** Unauthenticated shell: brand and form card over a transit map. */
export default function DefaultLayout({ children }: { children: ReactNode }) {
  const config = useSiteConfig();
  const isWebView = useWebViewMode();

  return (
    <div className="auth-shell">
      <div aria-hidden className="auth-art">
        <RouteMap />
      </div>
      <div className="auth-toolbar">
        <ThemeModeMenu />
      </div>
      <main className="auth-main">
        <Link className="auth-brand" to="/">
          <span className="app-brand-mark auth-brand-mark">
            <BrandLogo size={32} />
          </span>
          <span className="auth-brand-name">{config.name}</span>
        </Link>
        {children}
      </main>
      <VersionFooter
        containerClassName="auth-footer"
        poweredClassName="auth-footer-powered"
        version={isWebView ? config.app_version : config.version}
        versionClassName="auth-footer-version"
      />
    </div>
  );
}
