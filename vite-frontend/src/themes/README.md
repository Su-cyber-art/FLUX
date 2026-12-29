# FLUX Web 外观

Web 控制台默认使用银黑主题。背景、侧栏、卡片、文字、阴影和登录页线路图都使用中性灰阶。彩色用于区分隧道、流量方向和运行状态。

## 颜色

- **线路色** `--line-1` 到 `--line-8`：按隧道 ID 取色，同一条隧道在仪表盘、转发、隧道和监控页颜色一致。用 `lineStyle(tunnelId)`（`lib/line-color.ts`）设置 `--line`，用 `LineBadge` 显示带 ID 的线路牌。这组颜色的顺序保证相邻两条线路对色弱用户也能区分，调整后需要重新校验。
- **流量方向** `--flow-in`（蓝）和 `--flow-out`（橙）：入站和出站在所有页面固定用这两个颜色。文字用 `.flow-figure[data-dir]`，图表用 `chartStrokes.inbound` 和 `chartStrokes.outbound`。
- **状态**：正常时只有圆点带颜色，告警和异常时文字也变色，并写明原因。颜色不能单独表达状态。
- **强调色** `--native-tint` 默认使用银黑，浅色模式下主按钮为黑底白字，深色模式下为银底黑字。可在外观偏好中更换，线路色独立保留。

## 版式

- 一块内容只用一层表面加细线，不在卡片里再套框，不使用渐变和光晕。
- 使用系统字体：苹果设备上是 SF Pro 和苹方，其他平台用各自的默认字体，不加载网络字体。需要对齐的数字保持 `tabular-nums`。
- 桌面控件高 34px，手机 32px，行内图标按钮 28px。触屏上图标按钮的可点区域比图标大。
- 输入框字号小于 16px，`index.html` 在 iOS 上加了 `maximum-scale=1`，避免聚焦时页面放大，不要移除。

## 文件

- `styles/native-tokens.css` 定义颜色、字体、字号和间距，`styles/globals.css` 导入这些变量与 Tailwind 语义映射，`themes/context.tsx` 对接 Mantine。
- `styles/shell.css` 管理侧栏、顶栏和手机标签栏，`styles/components.css` 管理控件、徽章、状态点、列表工具栏和共享表面，`styles/responsive.css` 管理手机与触屏调整，`styles/pages/` 内的文件负责具体页面。
- 显示模式默认跟随设备，登录页和面板顶栏共用 `ThemeModeMenu`。偏好保存在 `flvx:theme` 和 `flvx:accent`，`system` 对应跟随系统，`native` 对应银黑。
- `index.html` 在首屏渲染前设置主题。修改画布色时，同步更新首屏背景、浏览器主题色和 `vite.config.ts` 中的 PWA 启动底色。
