# 1.0.09 开源补丁验证记录

2026-12-16，Ubuntu 24.04，目标内核 6.17.0-14-generic。两份累计补丁从 manifest.json 中的上游提交应用，在 source/ 内分别调用 build_all.sh 和 make_package_g300_driver.sh 构建 MAX9296A 驱动包。

| 项目 | MAX9296A |
|---|---|
| 模块数与解串器模块 | 14，max9296a |
| 包版本、g3xx 版本 | 1.0.09 |
| SSDT | max9296_g3xx.aml |
| 安装器预检 | 通过 |

MAX9296A 参照开发包 SHA-256 为 7408cc027fbce7ceccb45f7ac2a9ba06d9af8c00c0c11f23da4a53306dc28c04。重编的 14 个模块逐项比对 name、version、srcversion、vermagic 全部一致，14 个 ELF 的 .text 段逐字节一致。SSDT 的 AML 和 TGPIO 运行脚本逐字节一致。压缩模块文件和整包的哈希存在差异。

已核对安装包内部校验清单。实物板卡的接管、触发和出流仍待验证。

## 客户打包复测

从待提交目录的干净 Git 克隆应用补丁，按 MAX9296A 配置运行 03-build.sh 和 04-install.sh --check，均通过。MAX9296A 预编译包也通过 --archive 安装预检。重编包内含 37 个文件。对照开发包，重编包内的 11 个运行脚本和配套文件（含 reconnect.sh、switch_metadata.sh、verify.sh、隐藏的媒体发现脚本及 tgpio/）逐项 SHA-256 和归档权限一致。
