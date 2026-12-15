# Native 外观

项目根目录的 `DESIGN.md` 对应 Native 设计规范。桌面与移动端从
`styles/native-tokens.css` 读取同一套画布、玻璃材质、字体、间距和状态色。
`globals.css` 导入 Token 和 Tailwind 语义映射，
`context.tsx` 将 Mantine 控件接到同一套变量。

- 日常页面使用冷雾和局部暖光，仪表盘和登录页使用范围更大的渐变背景。
- 桌面端使用可折叠的玻璃侧栏，移动端使用浮动标签栏和「更多」面板。
- 卡片、表格、表单、弹层优先使用共享组件。列表分隔线和历史图表沿用 Native 的灰色和琥珀色。
- 深浅色受 `data-mantine-color-scheme` 控制。浏览器偏好保存在 `flvx:theme` 和 `flvx:accent`。
- 默认强调色是琥珀。外观设置仍可选择其他强调色，系统设置仍可配置壁纸。

共享样式集中在 `styles/components.css`，页面布局放在
`styles/pages/`，应用框架样式放在 `styles/shell.css`。
