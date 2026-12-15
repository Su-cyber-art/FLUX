import {
  type ReactNode,
  useCallback,
  useEffect,
  useMemo,
  useState,
} from "react";
import {
  ActionIcon,
  Tooltip,
  Button,
  TextInput,
  Select,
  MultiSelect,
} from "@mantine/core";
import {
  ArrowRight,
  Network,
  Plus,
  ShieldCheck,
  SquarePen,
  Trash2,
  Users,
  type LucideIcon,
} from "lucide-react";
import { useDisclosure } from "@mantine/hooks";

import toast from "@/lib/notifications";
import { AnimatedPage } from "@/components/animated-page";
import { PageLoadingState } from "@/components/page-state";
import { ConfirmDialog } from "@/components/confirm-dialog";
import { Card, CardBody } from "@/components/ui/card";
import {
  Modal,
  ModalBody,
  ModalContent,
  ModalFooter,
  ModalHeader,
} from "@/components/ui/modal";
import {
  assignGroupPermission,
  assignTunnelsToGroup,
  assignUsersToGroup,
  createTunnelGroup,
  createUserGroup,
  deleteTunnelGroup,
  deleteUserGroup,
  getAllUsers,
  getGroupPermissionList,
  getTunnelGroupList,
  getTunnelList,
  getUserGroupList,
  removeGroupPermission,
  updateTunnelGroup,
  updateUserGroup,
} from "@/api";
import { getAdminFlag } from "@/utils/session";

interface TunnelItem {
  id: number;
  name: string;
}

interface UserItem {
  id: number;
  user: string;
}

interface TunnelGroup {
  id: number;
  name: string;
  status: number;
  tunnelIds: number[];
  tunnelNames: string[];
  createdTime: number;
}

interface UserGroup {
  id: number;
  name: string;
  status: number;
  userIds: number[];
  userNames: string[];
  createdTime: number;
}

interface GroupPermission {
  id: number;
  userGroupId: number;
  userGroupName: string;
  tunnelGroupId: number;
  tunnelGroupName: string;
  createdTime: number;
}

const formatDate = (timestamp?: number): string => {
  if (!timestamp) {
    return "-";
  }

  return new Date(timestamp).toLocaleString();
};

interface GroupPanelItem {
  id: number;
  name: string;
  status: number;
  members: string[];
  createdTime: number;
}

const MEMBER_PREVIEW_LIMIT = 4;

const formatDay = (timestamp?: number): string => {
  if (!timestamp) {
    return "-";
  }

  return new Date(timestamp).toLocaleDateString("zh-CN");
};

/** Section heading row: icon + title + count on the left, actions on the right. */
function AccessSectionHead({
  icon: Icon,
  title,
  count,
  description,
  actions,
}: {
  icon: LucideIcon;
  title: string;
  count: number;
  description: string;
  actions?: ReactNode;
}) {
  return (
    <div className="access-section-head">
      <div className="min-w-0">
        <h2 className="section-label">
          <Icon className="text-default-500" size={14} />
          {title}
          <small className="tabular-nums">{count}</small>
        </h2>
        <p className="access-section-desc">{description}</p>
      </div>
      {actions}
    </div>
  );
}

/** One group family (tunnel or user groups): header, rows and empty state. */
function GroupPanel({
  icon,
  title,
  description,
  items,
  memberUnit,
  assignLabel,
  emptyText,
  onCreate,
  onAssign,
  onEdit,
  onDelete,
}: {
  icon: LucideIcon;
  title: string;
  description: string;
  items: GroupPanelItem[];
  memberUnit: string;
  assignLabel: string;
  emptyText: string;
  onCreate: () => void;
  onAssign: (id: number) => void;
  onEdit: (id: number) => void;
  onDelete: (item: GroupPanelItem) => void;
}) {
  return (
    <section className="min-w-0">
      <AccessSectionHead
        actions={
          <Button
            className="shrink-0"
            leftSection={<Plus size={14} />}
            size="xs"
            variant="default"
            onClick={onCreate}
          >
            新建
          </Button>
        }
        count={items.length}
        description={description}
        icon={icon}
        title={title}
      />
      {items.length === 0 ? (
        <div className="access-empty">{emptyText}</div>
      ) : (
        <ul className="access-list native-glass">
          {items.map((item) => {
            const hidden = item.members.length - MEMBER_PREVIEW_LIMIT;

            return (
              <li key={item.id} className="access-list-row">
                <div className="min-w-0 flex-1">
                  <div className="flex min-w-0 items-center gap-2.5">
                    <span
                      className="truncate text-[13px] font-medium text-foreground"
                      title={item.name}
                    >
                      {item.name}
                    </span>
                    {item.status !== 1 && (
                      <span className="status-dot shrink-0" data-tone="warning">
                        停用
                      </span>
                    )}
                  </div>
                  <p
                    className="mt-0.5 truncate text-xs text-default-500"
                    title={
                      item.members.length > 0
                        ? item.members.join("、")
                        : undefined
                    }
                  >
                    <span className="tabular-nums text-default-700">
                      {item.members.length}
                    </span>{" "}
                    {memberUnit}
                    {item.members.length === 0 ? (
                      <span className="text-default-400"> · 尚未分配</span>
                    ) : (
                      <>
                        {" · "}
                        {item.members.slice(0, MEMBER_PREVIEW_LIMIT).join("、")}
                        {hidden > 0 && (
                          <span className="text-default-400">
                            {" "}
                            等 +{hidden}
                          </span>
                        )}
                      </>
                    )}
                  </p>
                </div>
                <span
                  className="access-row-date"
                  title={`创建于 ${formatDate(item.createdTime)}`}
                >
                  {formatDay(item.createdTime)}
                </span>
                <div className="access-actions">
                  <Button
                    color="gray"
                    size="compact-sm"
                    variant="subtle"
                    onClick={() => onAssign(item.id)}
                  >
                    {assignLabel}
                  </Button>
                  <Tooltip label="编辑">
                    <ActionIcon
                      aria-label={`编辑 ${item.name}`}
                      color="gray"
                      variant="subtle"
                      onClick={() => onEdit(item.id)}
                    >
                      <SquarePen size={15} />
                    </ActionIcon>
                  </Tooltip>
                  <Tooltip label="删除">
                    <ActionIcon
                      aria-label={`删除 ${item.name}`}
                      color="red"
                      variant="subtle"
                      onClick={() => onDelete(item)}
                    >
                      <Trash2 size={15} />
                    </ActionIcon>
                  </Tooltip>
                </div>
              </li>
            );
          })}
        </ul>
      )}
    </section>
  );
}

export default function GroupPage() {
  const [loading, setLoading] = useState(true);
  const [isAdmin] = useState(getAdminFlag());

  const [tunnelGroups, setTunnelGroups] = useState<TunnelGroup[]>([]);
  const [userGroups, setUserGroups] = useState<UserGroup[]>([]);
  const [permissions, setPermissions] = useState<GroupPermission[]>([]);
  const [tunnels, setTunnels] = useState<TunnelItem[]>([]);
  const [users, setUsers] = useState<UserItem[]>([]);

  const [selectedUserGroupId, setSelectedUserGroupId] = useState<number | null>(
    null,
  );
  const [selectedTunnelGroupId, setSelectedTunnelGroupId] = useState<
    number | null
  >(null);

  const [savingPermission, setSavingPermission] = useState(false);
  const [pendingDelete, setPendingDelete] = useState<{
    kind: "tunnelGroup" | "userGroup" | "permission";
    id: number;
    name: string;
  } | null>(null);
  const [confirmLoading, setConfirmLoading] = useState(false);

  const [
    tunnelGroupModalOpen,
    { open: onTunnelGroupModalOpen, close: onTunnelGroupModalClose },
  ] = useDisclosure();
  const [
    userGroupModalOpen,
    { open: onUserGroupModalOpen, close: onUserGroupModalClose },
  ] = useDisclosure();
  const [
    tunnelAssignModalOpen,
    { open: onTunnelAssignModalOpen, close: onTunnelAssignModalClose },
  ] = useDisclosure();
  const [
    userAssignModalOpen,
    { open: onUserAssignModalOpen, close: onUserAssignModalClose },
  ] = useDisclosure();

  const [editingTunnelGroup, setEditingTunnelGroup] =
    useState<TunnelGroup | null>(null);
  const [editingUserGroup, setEditingUserGroup] = useState<UserGroup | null>(
    null,
  );
  const [groupName, setGroupName] = useState("");
  const [groupStatus, setGroupStatus] = useState("1");
  const [savingGroup, setSavingGroup] = useState(false);

  const [assignTunnelGroup, setAssignTunnelGroup] =
    useState<TunnelGroup | null>(null);
  const [assignUserGroup, setAssignUserGroup] = useState<UserGroup | null>(
    null,
  );
  const [selectedTunnelKeys, setSelectedTunnelKeys] = useState<Set<string>>(
    new Set(),
  );
  const [selectedUserKeys, setSelectedUserKeys] = useState<Set<string>>(
    new Set(),
  );
  const [savingAssign, setSavingAssign] = useState(false);

  const tunnelNameMap = useMemo(() => {
    const map = new Map<number, string>();

    tunnels.forEach((item) => {
      map.set(item.id, item.name);
    });

    return map;
  }, [tunnels]);

  const userNameMap = useMemo(() => {
    const map = new Map<number, string>();

    users.forEach((item) => {
      map.set(item.id, item.user);
    });

    return map;
  }, [users]);

  const selectedTunnelSummary = useMemo(() => {
    const value = Array.from(selectedTunnelKeys)
      .map((id) => tunnelNameMap.get(Number(id)) || id)
      .join("、");

    return value || "无";
  }, [selectedTunnelKeys, tunnelNameMap]);

  const selectedUserSummary = useMemo(() => {
    const value = Array.from(selectedUserKeys)
      .map((id) => userNameMap.get(Number(id)) || id)
      .join("、");

    return value || "无";
  }, [selectedUserKeys, userNameMap]);

  const loadData = useCallback(async () => {
    setLoading(true);
    try {
      const [tunnelGroupRes, userGroupRes, permissionRes, tunnelRes, userRes] =
        await Promise.all([
          getTunnelGroupList(),
          getUserGroupList(),
          getGroupPermissionList(),
          getTunnelList(),
          getAllUsers(),
        ]);

      if (tunnelGroupRes.code === 0) {
        setTunnelGroups(
          Array.isArray(tunnelGroupRes.data) ? tunnelGroupRes.data : [],
        );
      }
      if (userGroupRes.code === 0) {
        setUserGroups(
          Array.isArray(userGroupRes.data) ? userGroupRes.data : [],
        );
      }
      if (permissionRes.code === 0) {
        setPermissions(
          Array.isArray(permissionRes.data) ? permissionRes.data : [],
        );
      }
      if (tunnelRes.code === 0) {
        setTunnels(Array.isArray(tunnelRes.data) ? tunnelRes.data : []);
      }
      if (userRes.code === 0) {
        setUsers(Array.isArray(userRes.data) ? userRes.data : []);
      }

      if (
        tunnelGroupRes.code !== 0 ||
        userGroupRes.code !== 0 ||
        permissionRes.code !== 0
      ) {
        toast.error("部分分组数据加载失败");
      }
    } catch {
      toast.error("分组数据加载失败");
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    loadData();
  }, [loadData]);

  const openCreateTunnelGroup = () => {
    setEditingTunnelGroup(null);
    setGroupName("");
    setGroupStatus("1");
    onTunnelGroupModalOpen();
  };

  const openEditTunnelGroup = (group: TunnelGroup) => {
    setEditingTunnelGroup(group);
    setGroupName(group.name);
    setGroupStatus(String(group.status));
    onTunnelGroupModalOpen();
  };

  const openCreateUserGroup = () => {
    setEditingUserGroup(null);
    setGroupName("");
    setGroupStatus("1");
    onUserGroupModalOpen();
  };

  const openEditUserGroup = (group: UserGroup) => {
    setEditingUserGroup(group);
    setGroupName(group.name);
    setGroupStatus(String(group.status));
    onUserGroupModalOpen();
  };

  const saveTunnelGroup = async () => {
    if (!groupName.trim()) {
      toast.error("请输入分组名称");

      return;
    }
    setSavingGroup(true);
    try {
      const payload = { name: groupName.trim(), status: Number(groupStatus) };
      const res = editingTunnelGroup
        ? await updateTunnelGroup({ id: editingTunnelGroup.id, ...payload })
        : await createTunnelGroup(payload);

      if (res.code === 0) {
        toast.success(editingTunnelGroup ? "更新成功" : "创建成功");
        onTunnelGroupModalClose();
        loadData();
      } else {
        toast.error(res.msg || "保存失败");
      }
    } catch {
      toast.error("保存失败");
    } finally {
      setSavingGroup(false);
    }
  };

  const saveUserGroup = async () => {
    if (!groupName.trim()) {
      toast.error("请输入分组名称");

      return;
    }
    setSavingGroup(true);
    try {
      const payload = { name: groupName.trim(), status: Number(groupStatus) };
      const res = editingUserGroup
        ? await updateUserGroup({ id: editingUserGroup.id, ...payload })
        : await createUserGroup(payload);

      if (res.code === 0) {
        toast.success(editingUserGroup ? "更新成功" : "创建成功");
        onUserGroupModalClose();
        loadData();
      } else {
        toast.error(res.msg || "保存失败");
      }
    } catch {
      toast.error("保存失败");
    } finally {
      setSavingGroup(false);
    }
  };

  const handleDeleteTunnelGroup = async (id: number) => {
    try {
      const res = await deleteTunnelGroup(id);

      if (res.code === 0) {
        toast.success("删除成功");
        loadData();
      } else {
        toast.error(res.msg || "删除失败");
      }
    } catch {
      toast.error("删除失败");
    }
  };

  const handleDeleteUserGroup = async (id: number) => {
    try {
      const res = await deleteUserGroup(id);

      if (res.code === 0) {
        toast.success("删除成功");
        loadData();
      } else {
        toast.error(res.msg || "删除失败");
      }
    } catch {
      toast.error("删除失败");
    }
  };

  const openAssignTunnels = (group: TunnelGroup) => {
    setAssignTunnelGroup(group);
    setSelectedTunnelKeys(new Set(group.tunnelIds.map((id) => String(id))));
    onTunnelAssignModalOpen();
  };

  const openAssignUsers = (group: UserGroup) => {
    setAssignUserGroup(group);
    setSelectedUserKeys(new Set(group.userIds.map((id) => String(id))));
    onUserAssignModalOpen();
  };

  const saveAssignTunnels = async () => {
    if (!assignTunnelGroup) return;
    setSavingAssign(true);
    try {
      const tunnelIds = Array.from(selectedTunnelKeys).map((id) => Number(id));
      const res = await assignTunnelsToGroup({
        groupId: assignTunnelGroup.id,
        tunnelIds,
      });

      if (res.code === 0) {
        toast.success("分配成功");
        onTunnelAssignModalClose();
        loadData();
      } else {
        toast.error(res.msg || "分配失败");
      }
    } catch {
      toast.error("分配失败");
    } finally {
      setSavingAssign(false);
    }
  };

  const saveAssignUsers = async () => {
    if (!assignUserGroup) return;
    setSavingAssign(true);
    try {
      const userIds = Array.from(selectedUserKeys).map((id) => Number(id));
      const res = await assignUsersToGroup({
        groupId: assignUserGroup.id,
        userIds,
      });

      if (res.code === 0) {
        toast.success("分配成功");
        onUserAssignModalClose();
        loadData();
      } else {
        toast.error(res.msg || "分配失败");
      }
    } catch {
      toast.error("分配失败");
    } finally {
      setSavingAssign(false);
    }
  };

  const handleAssignPermission = async () => {
    if (!selectedUserGroupId || !selectedTunnelGroupId) {
      toast.error("请选择用户分组和隧道分组");

      return;
    }
    setSavingPermission(true);
    try {
      const res = await assignGroupPermission({
        userGroupId: selectedUserGroupId,
        tunnelGroupId: selectedTunnelGroupId,
      });

      if (res.code === 0) {
        toast.success(res.msg || "权限分配成功");
        loadData();
      } else {
        toast.error(res.msg || "权限分配失败");
      }
    } catch {
      toast.error("权限分配失败");
    } finally {
      setSavingPermission(false);
    }
  };

  const handleRemovePermission = async (id: number) => {
    try {
      const res = await removeGroupPermission(id);

      if (res.code === 0) {
        toast.success("权限回收成功");
        loadData();
      } else {
        toast.error(res.msg || "权限回收失败");
      }
    } catch {
      toast.error("权限回收失败");
    }
  };

  if (!isAdmin) {
    return (
      <div>
        <Card>
          <CardBody>
            <p className="text-danger">
              权限不足，只有管理员可以访问分组管理页面。
            </p>
          </CardBody>
        </Card>
      </div>
    );
  }

  const confirmPendingDelete = async () => {
    if (!pendingDelete) return;
    setConfirmLoading(true);
    try {
      if (pendingDelete.kind === "tunnelGroup") {
        await handleDeleteTunnelGroup(pendingDelete.id);
      } else if (pendingDelete.kind === "userGroup") {
        await handleDeleteUserGroup(pendingDelete.id);
      } else {
        await handleRemovePermission(pendingDelete.id);
      }
    } finally {
      setConfirmLoading(false);
      setPendingDelete(null);
    }
  };

  return (
    <AnimatedPage className="space-y-8">
      {loading ? (
        <PageLoadingState message="正在加载..." />
      ) : (
        <>
          <div className="grid gap-x-8 gap-y-7 lg:grid-cols-2">
            <GroupPanel
              assignLabel="分配用户"
              description="把用户归类，统一授予隧道分组"
              emptyText="暂无用户分组"
              icon={Users}
              items={userGroups.map((group) => ({
                ...group,
                members: group.userNames,
              }))}
              memberUnit="位用户"
              title="用户分组"
              onAssign={(id) => {
                const group = userGroups.find((item) => item.id === id);

                if (group) openAssignUsers(group);
              }}
              onCreate={openCreateUserGroup}
              onDelete={(item) =>
                setPendingDelete({
                  kind: "userGroup",
                  id: item.id,
                  name: item.name,
                })
              }
              onEdit={(id) => {
                const group = userGroups.find((item) => item.id === id);

                if (group) openEditUserGroup(group);
              }}
            />
            <GroupPanel
              assignLabel="分配隧道"
              description="把隧道归类，授权时整组生效"
              emptyText="暂无隧道分组"
              icon={Network}
              items={tunnelGroups.map((group) => ({
                ...group,
                members: group.tunnelNames,
              }))}
              memberUnit="条隧道"
              title="隧道分组"
              onAssign={(id) => {
                const group = tunnelGroups.find((item) => item.id === id);

                if (group) openAssignTunnels(group);
              }}
              onCreate={openCreateTunnelGroup}
              onDelete={(item) =>
                setPendingDelete({
                  kind: "tunnelGroup",
                  id: item.id,
                  name: item.name,
                })
              }
              onEdit={(id) => {
                const group = tunnelGroups.find((item) => item.id === id);

                if (group) openEditTunnelGroup(group);
              }}
            />
          </div>

          <section className="min-w-0">
            <AccessSectionHead
              count={permissions.length}
              description="授权后，用户分组内的用户可以使用隧道分组中的全部隧道"
              icon={ShieldCheck}
              title="权限分配"
            />
            <div className="access-list native-glass">
              <div className="group-grant-bar">
                <Select
                  clearable
                  searchable
                  aria-label="用户分组"
                  data={Array.from(userGroups).map((item) => ({
                    value: String(item.id),
                    label: item.name,
                  }))}
                  leftSection={<Users size={14} />}
                  placeholder="选择用户分组"
                  value={
                    selectedUserGroupId ? String(selectedUserGroupId) : null
                  }
                  onChange={(key) => {
                    setSelectedUserGroupId(key ? Number(key) : null);
                  }}
                />
                <span className="group-grant-arrow">
                  <ArrowRight size={14} />
                  <span>可使用</span>
                </span>
                <Select
                  clearable
                  searchable
                  aria-label="隧道分组"
                  data={Array.from(tunnelGroups).map((item) => ({
                    value: String(item.id),
                    label: item.name,
                  }))}
                  leftSection={<Network size={14} />}
                  placeholder="选择隧道分组"
                  value={
                    selectedTunnelGroupId ? String(selectedTunnelGroupId) : null
                  }
                  onChange={(key) => {
                    setSelectedTunnelGroupId(key ? Number(key) : null);
                  }}
                />
                <Button
                  disabled={!selectedUserGroupId || !selectedTunnelGroupId}
                  leftSection={<Plus size={15} />}
                  loading={savingPermission}
                  onClick={handleAssignPermission}
                >
                  授权
                </Button>
              </div>

              {permissions.length === 0 ? (
                <p className="px-4 py-8 text-center text-[13px] text-default-500">
                  暂无权限分配记录
                </p>
              ) : (
                <ul>
                  {permissions.map((item) => (
                    <li key={item.id} className="access-list-row">
                      <div className="flex min-w-0 flex-1 flex-wrap items-center gap-x-2.5 gap-y-1 text-[13px]">
                        <span className="inline-flex min-w-0 items-center gap-1.5 font-medium text-foreground">
                          <Users
                            className="shrink-0 text-default-400"
                            size={14}
                          />
                          <span className="truncate">
                            {item.userGroupName || `#${item.userGroupId}`}
                          </span>
                        </span>
                        <ArrowRight
                          className="shrink-0 text-default-400"
                          size={14}
                        />
                        <span className="inline-flex min-w-0 items-center gap-1.5 font-medium text-foreground">
                          <Network
                            className="shrink-0 text-default-400"
                            size={14}
                          />
                          <span className="truncate">
                            {item.tunnelGroupName || `#${item.tunnelGroupId}`}
                          </span>
                        </span>
                      </div>
                      <span
                        className="access-row-date"
                        title={`授权于 ${formatDate(item.createdTime)}`}
                      >
                        {formatDay(item.createdTime)}
                      </span>
                      <Button
                        color="red"
                        size="compact-sm"
                        variant="subtle"
                        onClick={() =>
                          setPendingDelete({
                            kind: "permission",
                            id: item.id,
                            name: `${item.userGroupName || item.userGroupId} → ${item.tunnelGroupName || item.tunnelGroupId}`,
                          })
                        }
                      >
                        回收
                      </Button>
                    </li>
                  ))}
                </ul>
              )}
            </div>
          </section>

          <ConfirmDialog
            confirmLabel={
              pendingDelete?.kind === "permission" ? "回收" : "删除"
            }
            loading={confirmLoading}
            message={
              pendingDelete?.kind === "permission"
                ? `回收“${pendingDelete.name}”后，该用户分组将不能再使用这些隧道。`
                : `确定删除“${pendingDelete?.name ?? ""}”吗？此操作无法撤销。`
            }
            opened={pendingDelete !== null}
            title={
              pendingDelete?.kind === "permission" ? "回收权限" : "删除分组"
            }
            onClose={() => setPendingDelete(null)}
            onConfirm={() => void confirmPendingDelete()}
          />

          <Modal
            opened={tunnelGroupModalOpen}
            onClose={onTunnelGroupModalClose}
          >
            <ModalContent>
              <ModalHeader>
                <h2>{editingTunnelGroup ? "编辑隧道分组" : "新建隧道分组"}</h2>
              </ModalHeader>
              <ModalBody>
                <TextInput
                  label="分组名称"
                  value={groupName}
                  onChange={(e) => setGroupName(e.target.value)}
                />
                <Select
                  data={[
                    { value: "1", label: "启用" },
                    { value: "0", label: "停用" },
                  ]}
                  label="状态"
                  value={groupStatus}
                  onChange={(key) => {
                    if (key) {
                      setGroupStatus(String(key));
                    }
                  }}
                />
              </ModalBody>
              <ModalFooter>
                <Button
                  color="gray"
                  variant="subtle"
                  onClick={onTunnelGroupModalClose}
                >
                  取消
                </Button>
                <Button loading={savingGroup} onClick={saveTunnelGroup}>
                  保存
                </Button>
              </ModalFooter>
            </ModalContent>
          </Modal>

          <Modal opened={userGroupModalOpen} onClose={onUserGroupModalClose}>
            <ModalContent>
              <ModalHeader>
                <h2>{editingUserGroup ? "编辑用户分组" : "新建用户分组"}</h2>
              </ModalHeader>
              <ModalBody>
                <TextInput
                  label="分组名称"
                  value={groupName}
                  onChange={(e) => setGroupName(e.target.value)}
                />
                <Select
                  data={[
                    { value: "1", label: "启用" },
                    { value: "0", label: "停用" },
                  ]}
                  label="状态"
                  value={groupStatus}
                  onChange={(key) => {
                    if (key) {
                      setGroupStatus(String(key));
                    }
                  }}
                />
              </ModalBody>
              <ModalFooter>
                <Button
                  color="gray"
                  variant="subtle"
                  onClick={onUserGroupModalClose}
                >
                  取消
                </Button>
                <Button loading={savingGroup} onClick={saveUserGroup}>
                  保存
                </Button>
              </ModalFooter>
            </ModalContent>
          </Modal>

          <Modal
            opened={tunnelAssignModalOpen}
            onClose={onTunnelAssignModalClose}
          >
            <ModalContent>
              <ModalHeader>
                <h2>分配隧道</h2>
                <p>{assignTunnelGroup?.name}</p>
              </ModalHeader>
              <ModalBody className="min-w-0">
                <MultiSelect
                  searchable
                  className="min-w-0"
                  classNames={{ input: "max-w-full" }}
                  data={Array.from(tunnels).map((item) => ({
                    value: String(item.id),
                    label: item.name,
                  }))}
                  label="选择隧道"
                  value={Array.from(selectedTunnelKeys, String)}
                  onChange={(values) => {
                    setSelectedTunnelKeys(new Set(values));
                  }}
                />
                <p
                  className="w-full min-w-0 max-w-full text-xs text-default-500 truncate"
                  title={`当前已选：${selectedTunnelSummary}`}
                >
                  当前已选：{selectedTunnelSummary}
                </p>
                <p className="text-xs text-default-500">
                  不选择任何隧道并保存将清空该分组成员。
                </p>
              </ModalBody>
              <ModalFooter>
                <Button
                  color="gray"
                  variant="subtle"
                  onClick={onTunnelAssignModalClose}
                >
                  取消
                </Button>
                <Button loading={savingAssign} onClick={saveAssignTunnels}>
                  保存
                </Button>
              </ModalFooter>
            </ModalContent>
          </Modal>

          <Modal opened={userAssignModalOpen} onClose={onUserAssignModalClose}>
            <ModalContent>
              <ModalHeader>
                <h2>分配用户</h2>
                <p>{assignUserGroup?.name}</p>
              </ModalHeader>
              <ModalBody className="min-w-0">
                <MultiSelect
                  searchable
                  className="min-w-0"
                  classNames={{ input: "max-w-full" }}
                  data={Array.from(users).map((item) => ({
                    value: String(item.id),
                    label: item.user,
                  }))}
                  label="选择用户"
                  value={Array.from(selectedUserKeys, String)}
                  onChange={(values) => {
                    setSelectedUserKeys(new Set(values));
                  }}
                />
                <p
                  className="w-full min-w-0 max-w-full text-xs text-default-500 truncate"
                  title={`当前已选：${selectedUserSummary}`}
                >
                  当前已选：{selectedUserSummary}
                </p>
                <p className="text-xs text-default-500">
                  不选择任何用户并保存将清空该分组成员。
                </p>
              </ModalBody>
              <ModalFooter>
                <Button
                  color="gray"
                  variant="subtle"
                  onClick={onUserAssignModalClose}
                >
                  取消
                </Button>
                <Button loading={savingAssign} onClick={saveAssignUsers}>
                  保存
                </Button>
              </ModalFooter>
            </ModalContent>
          </Modal>
        </>
      )}
    </AnimatedPage>
  );
}
