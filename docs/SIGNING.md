# IPA 签名与共享权限

交付的 IPA 是 iPhone ARM64 的待签名安装包，使用你自己的签名软件安装。无需将任何证书、密码或 Apple 账号交给本项目。

| 目标 | Bundle ID |
| --- | --- |
| 主 App | `com.zboop.yubai` |
| 桌面小组件 | `com.zboop.yubai.widget` |
| App Group | `group.com.zboop.yubai` |
| 草稿链接 | `yubai://draft/<UUID>` |

请签名工具同时处理主 App 和 `PlugIns/YubaiWidget.appex`。如果工具调整 Bundle ID 或 App Group，需要保证主 App 与扩展仍使用同一个、有效授权的共享组；仅改签名而未正确保留共享权限时，小组件无法读取主 App 账目。

IPA 同时附 `App.entitlements` 与 `Widget.entitlements` 作为所需权限清单。权限最终能否生效取决于签名工具与其使用的描述文件，不能仅凭写入 entitlement 文本获得授权。

主 App 对缺失 App Group 做了降级处理，可在自己的私有容器记账；设置页会显示小组件共享空间状态。快捷指令文件参数仍通过 App Intents 传入，不读取其他 App 数据库。

当前包不含屏幕广播扩展，不需要持续录屏。
