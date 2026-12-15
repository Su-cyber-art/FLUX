# FLUX Web 外观

Web 控制台默认使用黑白灰主题，沿用项目根目录 `DESIGN.md` 的系统字体与触控习惯。桌面端采用更紧凑的字号、行高和控件间距。玻璃效果集中在导航和浮层，表格、表单与图表使用高不透明度背景。

- `styles/native-tokens.css` 定义颜色、间距与尺寸，`styles/globals.css` 导入这些变量与 Tailwind 语义映射，`themes/context.tsx` 对接 Mantine。
- `styles/shell.css` 管理可折叠侧栏、顶栏、移动端标签栏与快速访问。`styles/components.css` 管理控件和共享样式。`styles/pages/` 内的文件负责具体页面。
- 桌面常规控件高 36px，窄屏和触控设备使用 44px。列表根据可用宽度切换布局，移动端弹窗保留滚动正文与安全区。
- 登录页和仪表盘共用装饰线条。账户总量和近 24 小时流量分开显示。监控曲线通过明暗、实线与虚线区分，状态标记使用实心、空心和菱形等形状。
- 主题由 `data-mantine-color-scheme` 控制，偏好保存在 `flvx:theme` 和 `flvx:accent`。`native` 对应黑白灰。手动选择的强调色、自定义壁纸和站点标识继续生效。
