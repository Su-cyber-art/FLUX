import { Suspense, useEffect, useState, type CSSProperties } from "react";
import { Link, Outlet, useLocation, useNavigate } from "react-router-dom";
import {
  ActionIcon,
  Alert,
  Avatar,
  Box,
  Button,
  Group,
  Kbd,
  Menu,
  NavLink,
  ScrollArea,
  Stack,
  Text,
  TextInput,
  Title,
  Tooltip,
  UnstyledButton,
} from "@mantine/core";
import { useDisclosure, useHotkeys } from "@mantine/hooks";
import {
  ChevronDown,
  ChevronRight,
  Ellipsis,
  LogOut,
  Moon,
  PanelLeftClose,
  PanelLeftOpen,
  Search,
  Settings,
  Sun,
  UserRound,
} from "lucide-react";

import { navigation } from "@/config/navigation";
import { useSession } from "@/hooks/use-session";
import { useSiteConfig } from "@/hooks/use-site-config";
import { useH5Mode } from "@/hooks/useH5Mode";
import { useThemeContext } from "@/themes/context";
import { BrandLogo } from "@/components/brand-logo";
import { PageLoadingState } from "@/components/page-state";
import { PageErrorBoundary } from "@/components/page-error-boundary";
import { VersionFooter } from "@/components/version-footer";
import {
  Modal,
  ModalBody,
  ModalContent,
  ModalHeader,
} from "@/components/ui/modal";
import { getMonitorAccess } from "@/api";
import { safeLogout } from "@/utils/logout";

function greeting() {
  const hour = new Date().getHours();

  if (hour < 6) return "夜深了";
  if (hour < 11) return "早上好";
  if (hour < 13) return "中午好";
  if (hour < 18) return "下午好";

  return "晚上好";
}

export default function ApplicationLayout() {
  const session = useSession();
  const config = useSiteConfig();
  const location = useLocation();
  const navigate = useNavigate();
  const isMobile = useH5Mode();
  const { effectiveMode, setMode } = useThemeContext();
  const [mobileOpened, { open: openMobile, close: closeMobile }] =
    useDisclosure();
  const [searchOpened, { open: openSearch, close: closeSearch }] =
    useDisclosure();
  const [collapsed, setCollapsed] = useState(
    () => localStorage.getItem("sidebar_collapsed") === "true",
  );
  const [search, setSearch] = useState("");
  const [selected, setSelected] = useState(0);
  const [monitorAllowed, setMonitorAllowed] = useState<boolean | null>(
    session.isAdmin ? true : null,
  );
  const current =
    navigation.find((item) => item.path === location.pathname) ?? navigation[0];
  const available = navigation.filter(
    (item) => !item.adminOnly || session.isAdmin,
  );
  const isDashboard = current.path === "/dashboard";
  const mobileTabs = available.filter((item) => item.mobileLabel);
  const activeTab = mobileTabs.findIndex((item) => item.path === current.path);
  const tabIndex =
    mobileOpened || activeTab < 0 ? mobileTabs.length : activeTab;
  const isNavDisabled = (path: string) =>
    path === "/monitor" && monitorAllowed !== true;
  const matches = available.filter(
    (item) =>
      (item.title + item.description).includes(search.trim()) &&
      (item.path !== "/monitor" || monitorAllowed),
  );

  const openMatch = (index: number) => {
    const match = matches[index];

    if (!match) return;
    navigate(match.path);
    closeSearch();
  };

  useHotkeys([["mod+K", () => openSearch()]]);
  useEffect(() => {
    closeMobile();
    closeSearch();
    setSearch("");
    setSelected(0);
    window.scrollTo(0, 0);
  }, [location.pathname]);
  useEffect(() => {
    if (session.isAdmin) {
      setMonitorAllowed(true);

      return;
    }
    let cancelled = false;

    setMonitorAllowed(null);
    const refreshAccess = () => {
      void getMonitorAccess()
        .then((response) => {
          if (!cancelled)
            setMonitorAllowed(
              response.code === 0 ? Boolean(response.data?.allowed) : true,
            );
        })
        .catch(() => {
          if (!cancelled) setMonitorAllowed(true);
        });
    };

    refreshAccess();
    window.addEventListener("focus", refreshAccess);

    return () => {
      cancelled = true;
      window.removeEventListener("focus", refreshAccess);
    };
  }, [session.isAdmin, session.token, location.pathname]);
  const compact = collapsed && !isMobile;
  const denied =
    (current.adminOnly && !session.isAdmin) ||
    (current.path === "/monitor" && monitorAllowed === false);
  const toggleSidebar = () => {
    setCollapsed((previous) => {
      localStorage.setItem("sidebar_collapsed", String(!previous));

      return !previous;
    });
  };

  const userName = session.name || "用户";
  const roleName = session.isAdmin ? "管理员" : "成员";
  const themeLabel = effectiveMode === "dark" ? "切换浅色模式" : "切换深色模式";
  const themeToggle = (
    <Tooltip label={themeLabel} position="bottom">
      <ActionIcon
        aria-label={themeLabel}
        className="app-toolbar-circle"
        variant="default"
        onClick={(event) =>
          setMode(effectiveMode === "dark" ? "light" : "dark", {
            x: event.clientX,
            y: event.clientY,
          })
        }
      >
        {effectiveMode === "dark" ? <Sun size={20} /> : <Moon size={20} />}
      </ActionIcon>
    </Tooltip>
  );
  const userMenu = (
    <Menu
      withinPortal
      position="bottom-end"
      shadow="md"
      width={220}
      zIndex={450}
    >
      <Menu.Target>
        <UnstyledButton aria-label="账号菜单" className="app-account">
          <span aria-hidden className="app-account-avatar">
            {Array.from(userName)[0].toUpperCase()}
          </span>
          {!isMobile && (
            <>
              <span className="app-account-name">{userName}</span>
              <ChevronDown aria-hidden size={14} />
            </>
          )}
        </UnstyledButton>
      </Menu.Target>
      <Menu.Dropdown>
        <div className="flex items-center gap-2.5 px-3 pb-2.5 pt-2">
          <Avatar color="gray" name={userName} radius="xl" size={32} />
          <div className="min-w-0">
            <Text truncate fw={600} size="sm">
              {userName}
            </Text>
            <Text c="dimmed" size="xs">
              {roleName}
            </Text>
          </div>
        </div>
        <Menu.Divider />
        <Menu.Item
          component={Link}
          leftSection={<UserRound size={15} />}
          to="/profile"
        >
          个人中心
        </Menu.Item>
        {session.isAdmin && (
          <Menu.Item
            component={Link}
            leftSection={<Settings size={15} />}
            to="/config"
          >
            系统设置
          </Menu.Item>
        )}
        <Menu.Divider />
        <Menu.Item
          color="red"
          leftSection={<LogOut size={15} />}
          onClick={() => safeLogout()}
        >
          退出登录
        </Menu.Item>
      </Menu.Dropdown>
    </Menu>
  );
  const sidebarToggle = (
    <Tooltip label={compact ? "展开侧栏" : "收起侧栏"} position="right">
      <ActionIcon
        aria-label={compact ? "展开侧栏" : "收起侧栏"}
        color="gray"
        variant="subtle"
        onClick={toggleSidebar}
      >
        {compact ? <PanelLeftOpen size={16} /> : <PanelLeftClose size={16} />}
      </ActionIcon>
    </Tooltip>
  );

  const brand = (
    <Link
      aria-label={`${config.name} 首页`}
      className="app-brand"
      to="/dashboard"
    >
      <span className="app-brand-mark">
        <BrandLogo size={30} />
      </span>
      {!compact && (
        <Text truncate className="app-brand-name">
          {config.name}
        </Text>
      )}
    </Link>
  );

  const renderNavigation = (condensed: boolean) =>
    Array.from(new Set(available.map((item) => item.group))).map((group) => (
      <Box key={group} className="app-nav-group">
        {!condensed && <Text className="app-nav-heading">{group}</Text>}
        <Stack className="app-nav-links" gap={0}>
          {available
            .filter((item) => item.group === group)
            .map((item) => {
              const disabled = isNavDisabled(item.path);
              const active = location.pathname === item.path;
              const Icon = item.icon;

              return (
                <Tooltip
                  key={item.path}
                  disabled={!condensed}
                  label={disabled ? "暂无监控权限" : item.title}
                  position="right"
                >
                  <NavLink
                    active={active}
                    aria-current={active ? "page" : undefined}
                    aria-label={item.title}
                    className="app-nav-item"
                    component={Link}
                    disabled={disabled}
                    label={condensed ? null : item.title}
                    leftSection={<Icon aria-hidden size={17} />}
                    to={item.path}
                    onClick={(event) => {
                      if (disabled) event.preventDefault();
                      else closeMobile();
                    }}
                  />
                </Tooltip>
              );
            })}
        </Stack>
      </Box>
    ));

  const version = (
    <VersionFooter
      containerClassName="app-version"
      poweredClassName="app-version-powered"
      version={config.version}
      versionClassName="app-version-number"
    />
  );

  const mobileSearch = (className: string) => (
    <ActionIcon
      aria-label="搜索页面"
      className={className}
      variant="default"
      onClick={openSearch}
    >
      <Search aria-hidden size={22} />
    </ActionIcon>
  );

  return (
    <Box
      className="app-shell"
      data-compact={compact || undefined}
      data-mobile={isMobile || undefined}
    >
      {!isMobile && (
        <aside className="app-navbar">
          <div className="app-brand-row">{brand}</div>
          <ScrollArea className="app-nav-scroll" type="auto">
            <nav aria-label="主导航">{renderNavigation(compact)}</nav>
          </ScrollArea>
          <div className="app-sidebar-footer">
            {!compact && version}
            {sidebarToggle}
          </div>
        </aside>
      )}
      <main className="app-main">
        <header className="app-header">
          <div className="app-header-inner">
            {isMobile ? (
              <div className="app-context-pill">{brand}</div>
            ) : (
              <nav aria-label="当前位置" className="app-breadcrumb">
                <span>{current.group}</span>
                <ChevronRight aria-hidden size={13} />
                <span>{current.title}</span>
              </nav>
            )}
            <Group className="app-header-actions" gap={8} wrap="nowrap">
              {isMobile ? (
                mobileSearch("app-toolbar-circle app-mobile-header-search")
              ) : (
                <UnstyledButton
                  className="app-quick-search"
                  onClick={openSearch}
                >
                  <Search aria-hidden size={17} />
                  <span>搜索页面…</span>
                  <Kbd size="xs">
                    {/Mac|iPhone|iPad/.test(navigator.platform)
                      ? "⌘ K"
                      : "Ctrl K"}
                  </Kbd>
                </UnstyledButton>
              )}
              {themeToggle}
              {userMenu}
            </Group>
          </div>
        </header>
        <div className="app-content">
          <header key={current.path} className="app-page-heading">
            <Title order={1}>
              {isDashboard ? `${greeting()}，${userName}` : current.title}
            </Title>
            {isDashboard && (
              <time>
                {new Date().toLocaleDateString("zh-CN", {
                  month: "long",
                  day: "numeric",
                  weekday: "long",
                })}
              </time>
            )}
          </header>
          {denied ? (
            <Alert color="orange" title="暂无访问权限">
              请联系管理员授权。
              <Button
                component={Link}
                mt="md"
                size="xs"
                to="/dashboard"
                variant="light"
              >
                返回仪表盘
              </Button>
            </Alert>
          ) : (
            <PageErrorBoundary key={`route:${location.pathname}`}>
              <div className="app-route">
                <Suspense
                  fallback={<PageLoadingState message="正在加载页面…" />}
                >
                  <Outlet />
                </Suspense>
              </div>
            </PageErrorBoundary>
          )}
        </div>
      </main>
      {isMobile && (
        <>
          <div className="app-mobile-dock">
            <nav
              aria-label="主导航"
              className="app-mobile-tabs"
              style={{ "--active-tab": tabIndex } as CSSProperties}
            >
              {mobileTabs.map((item) => {
                const active = item.path === current.path;
                const Icon = item.icon;
                const disabled = isNavDisabled(item.path);

                return (
                  <UnstyledButton
                    key={item.path}
                    aria-current={active ? "page" : undefined}
                    aria-disabled={disabled || undefined}
                    aria-label={item.title}
                    className="app-mobile-tab"
                    component={Link}
                    data-active={(active && !mobileOpened) || undefined}
                    tabIndex={disabled ? -1 : undefined}
                    to={item.path}
                    onClick={(event) => {
                      if (disabled) event.preventDefault();
                    }}
                  >
                    <Icon aria-hidden size={24} />
                    <span>{item.mobileLabel}</span>
                  </UnstyledButton>
                );
              })}
              <UnstyledButton
                aria-expanded={mobileOpened}
                aria-haspopup="dialog"
                className="app-mobile-tab"
                data-active={tabIndex === mobileTabs.length || undefined}
                onClick={openMobile}
              >
                <Ellipsis aria-hidden size={24} />
                <span>更多</span>
              </UnstyledButton>
            </nav>
            {mobileSearch("app-toolbar-circle app-mobile-search")}
          </div>
          <Modal opened={mobileOpened} onClose={closeMobile}>
            <ModalContent>
              <ModalHeader>全部页面</ModalHeader>
              <ModalBody className="app-mobile-menu">
                <nav aria-label="全部页面">{renderNavigation(false)}</nav>
                {version}
              </ModalBody>
            </ModalContent>
          </Modal>
        </>
      )}
      <Modal opened={searchOpened} size="md" onClose={closeSearch}>
        <ModalContent>
          <ModalHeader>快速访问</ModalHeader>
          <ModalBody>
            <TextInput
              data-autofocus
              aria-activedescendant={
                matches[selected] ? `page-match-${selected}` : undefined
              }
              aria-controls="page-matches"
              aria-expanded={searchOpened}
              aria-label="搜索页面名称"
              className="native-search"
              leftSection={<Search size={16} />}
              placeholder="搜索页面名称或功能…"
              role="combobox"
              value={search}
              onChange={(event) => {
                setSearch(event.currentTarget.value);
                setSelected(0);
              }}
              onKeyDown={(event) => {
                // Enter also confirms an IME candidate; don't navigate then.
                if (event.nativeEvent.isComposing) return;
                if (event.key === "ArrowDown" || event.key === "ArrowUp") {
                  event.preventDefault();
                  const step = event.key === "ArrowDown" ? 1 : -1;

                  if (!matches.length) return;
                  const next =
                    (selected + step + matches.length) % matches.length;

                  setSelected(next);
                  document
                    .getElementById(`page-match-${next}`)
                    ?.scrollIntoView({ block: "nearest" });
                }
                if (event.key === "Enter") openMatch(selected);
              }}
            />
            <div className="app-quick-results" id="page-matches" role="listbox">
              {matches.map((item, index) => (
                <UnstyledButton
                  key={item.path}
                  aria-selected={index === selected}
                  className="app-quick-item"
                  data-selected={index === selected || undefined}
                  id={`page-match-${index}`}
                  role="option"
                  onClick={() => openMatch(index)}
                  onMouseEnter={() => setSelected(index)}
                >
                  <item.icon aria-hidden size={17} />
                  <span className="min-w-0 flex-1">
                    <span className="block truncate text-sm font-medium">
                      {item.title}
                    </span>
                    <span className="block truncate text-xs text-default-500">
                      {item.description}
                    </span>
                  </span>
                  <span className="app-quick-enter">↵ 打开</span>
                </UnstyledButton>
              ))}
              {!matches.length && (
                <Text c="dimmed" py="lg" size="sm" ta="center">
                  没有匹配的页面
                </Text>
              )}
            </div>
          </ModalBody>
        </ModalContent>
      </Modal>
    </Box>
  );
}
