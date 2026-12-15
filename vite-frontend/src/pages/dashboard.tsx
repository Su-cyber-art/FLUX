import { useState } from "react";
import { Skeleton, Button, ActionIcon } from "@mantine/core";
import { Copy } from "lucide-react";

import toast from "@/lib/notifications";
import { AnimatedPage } from "@/components/animated-page";
import { TrafficSplit } from "@/pages/dashboard/components/traffic-split";
import {
  Modal,
  ModalContent,
  ModalHeader,
  ModalBody,
} from "@/components/ui/modal";
import { AnnouncementBanner } from "@/pages/dashboard/components/announcement-banner";
import { AnnouncementModal } from "@/pages/dashboard/components/announcement-modal";
import { FlowChartCard } from "@/pages/dashboard/components/flow-chart-card";
import { ForwardOverview } from "@/pages/dashboard/components/forward-overview";
import { NodeExpiryPanel } from "@/pages/dashboard/components/node-expiry-panel";
import { TunnelAccessList } from "@/pages/dashboard/components/tunnel-access-list";
import { useDashboardData } from "@/pages/dashboard/use-dashboard-data";
import { formatTraffic } from "@/utils/traffic";
import { AccountSummary } from "@/pages/dashboard/components/account-summary";

function DashboardSkeleton() {
  return (
    <div aria-busy="true" className="dashboard-page" role="status">
      <span className="sr-only">正在加载数据…</span>
      <Skeleton h={145} radius="xl" />
      <Skeleton h={320} radius="xl" />
    </div>
  );
}

export default function DashboardPage() {
  const {
    loading,
    userInfo,
    userTunnels,
    forwardList,
    statisticsFlows,
    nodeExpiryReminders,
    isAdmin,
    announcement,
    isAnnouncementModalOpen,
    setIsAnnouncementModalOpen,
    dismissAnnouncementModal,
  } = useDashboardData();

  const [addressModal, setAddressModal] = useState<{
    title: string;
    addresses: string[];
  } | null>(null);

  const copyText = async (text: string) => {
    try {
      await navigator.clipboard.writeText(text);
      toast.success("已复制");
    } catch {
      toast.error("复制失败");
    }
  };

  const openAddresses = (title: string, addresses: string[]) => {
    if (addresses.length === 1) {
      void copyText(addresses[0]);

      return;
    }
    setAddressModal({ title, addresses });
  };

  // 最近 24 小时（含当前小时），缺失的小时补 0
  const flowChartData = (() => {
    const flowMap = new Map(
      statisticsFlows.map((item) => [item.time, item.flow || 0]),
    );
    const now = Date.now();

    return Array.from({ length: 24 }, (_, index) => {
      const hour = new Date(now - (23 - index) * 60 * 60 * 1000).getHours();
      const time = `${hour.toString().padStart(2, "0")}:00`;

      return { time, flow: flowMap.get(time) ?? 0 };
    });
  })();

  if (loading) {
    return <DashboardSkeleton />;
  }

  const showReminders = isAdmin && nodeExpiryReminders.length > 0;

  return (
    <AnimatedPage className="dashboard-page">
      <AccountSummary
        forwardList={forwardList}
        isAdmin={isAdmin}
        userInfo={userInfo}
      />
      <div className="dashboard-overview">
        <FlowChartCard
          chartData={flowChartData}
          formatFlow={formatTraffic}
          hasData={statisticsFlows.length > 0}
        />
        <TrafficSplit
          incoming={userInfo.inFlow || 0}
          outgoing={userInfo.outFlow || 0}
        />
      </div>

      {announcement && (
        <>
          <AnnouncementBanner announcement={announcement} />
          <AnnouncementModal
            announcement={announcement}
            opened={isAnnouncementModalOpen}
            onClose={() => setIsAnnouncementModalOpen(false)}
            onDontShowAgain={dismissAnnouncementModal}
          />
        </>
      )}
      {showReminders && <NodeExpiryPanel reminders={nodeExpiryReminders} />}

      {!isAdmin && (
        <TunnelAccessList
          forwardCount={(tunnelId) =>
            forwardList.filter((forward) => forward.tunnelId === tunnelId)
              .length
          }
          tunnels={userTunnels}
        />
      )}

      <ForwardOverview forwards={forwardList} onAddresses={openAddresses} />

      <Modal
        opened={addressModal !== null}
        size="lg"
        onClose={() => setAddressModal(null)}
      >
        <ModalContent>
          <ModalHeader>
            {addressModal?.title}（{addressModal?.addresses.length} 个）
          </ModalHeader>
          <ModalBody className="pb-6">
            <div className="flex justify-end">
              <Button
                leftSection={<Copy size={14} />}
                size="xs"
                variant="default"
                onClick={() =>
                  void copyText(addressModal?.addresses.join("\n") ?? "")
                }
              >
                复制全部
              </Button>
            </div>
            <ul className="max-h-72 divide-y divide-divider overflow-y-auto rounded-lg border border-divider">
              {addressModal?.addresses.map((address) => (
                <li
                  key={address}
                  className="flex items-center justify-between gap-3 px-3 py-1.5"
                >
                  <code className="mono-value min-w-0 truncate">{address}</code>
                  <ActionIcon
                    aria-label={`复制 ${address}`}
                    color="gray"
                    size={30}
                    variant="subtle"
                    onClick={() => void copyText(address)}
                  >
                    <Copy size={14} />
                  </ActionIcon>
                </li>
              ))}
            </ul>
          </ModalBody>
        </ModalContent>
      </Modal>
    </AnimatedPage>
  );
}
