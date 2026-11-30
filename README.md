# 码册 Codebook

码册（CodeBook）—— 码与文档轻工具箱。以"扫码之后的管理"为卖点：批量扫码 + 去重 + 历史标签 + 批量生成 + 文档扫描。轻量、专注"扫得多、管得住、导得出"的个人工具。

## 功能

- **扫码**：连续扫码（内容 + 位置 + TTL 三维去重）、单次扫码（系统安全扫码控件 / 自定义相机双选项）、相册识码（安全控件临时授权）、待入库列表确认后写库
- **生成**：文本 / URL / WiFi / 联系人 / vCard 五种内容生成 QR 码；多行文本批量生成并打包导出
- **历史**：关键字搜索、标签与备注编辑、长按复制/删除、CSV / JSON 导出、按保留时长自动清理
- **文档**：Vision Kit 文档扫描（DOC + SHEET），自动命名拷入沙箱并建立本地索引
- **设置**：扫码震动 / 声音反馈、默认码图尺寸、历史保留时长
- **界面**：沉浸光感 Tab 框架（HdsNavigation + HdsTabs），深色模式与中英文自适应

## 技术栈

- ArkTS + ArkUI（Stage 模型），compatibleSdkVersion 6.1.1(24)，targetSdkVersion 26.0.0
- `@kit.ScanKit`（customScan / detectBarcode / generateBarcode）
- Vision Kit DocumentScanner（`@kit.VisionKit`）
- RelationalStore（`@kit.ArkData`）+ Preferences + Core File Kit
- `@kit.UIDesignKit`（HdsNavigation / HdsTabs / hdsMaterial）

## 构建与运行

1. 使用 DevEco Studio 打开工程，首次构建前在 DevEco 中配置签名，或复制 `build-profile.example.json5` 为 `build-profile.json5` 并填写本机签名信息
2. 常规构建：DevEco Studio 中直接运行；或使用 DevEco 自带 hvigor 命令行：

   ```bash
   DEVECO_SDK_HOME="<DevEco Studio 安装路径>/sdk" \
     "<DevEco Studio 安装路径>/tools/hvigor/bin/hvigorw" \
     --mode module -p module=entry@default -p product=default assembleHap --no-daemon
   ```

3. 测试：用例位于 `entry/src/test/`（LocalUnit）与 `entry/src/ohosTest/`（Instrument），框架为 Hypium + hamock
4. 静态检查：`code-linter.json5`（`@performance/recommended` + `@typescript-eslint/recommended` + security 规则）

## 注意事项

- customScan 与 generateBarcode 在模拟器上不可用，需真机验证
- 相机权限在用户点击扫码时按需申请，不随应用启动弹出
- 部分机型不支持表格（SHEET）提取，属系统能力差异

## 许可证

本项目基于 [GPL-3.0](https://www.gnu.org/licenses/gpl-3.0.html) 协议发布。任何基于本项目的二次分发或修改都必须遵循同一协议并开放源代码。
