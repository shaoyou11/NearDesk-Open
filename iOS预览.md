# NearDesk iPhone 与 Mac 1.7.3

## 双向联动

按 README 配置独立标识和签名。Mac 使用 NearDeskMac，iPhone 使用 NearDesk，两端登录同一 iCloud 账户。无需另行运行 NearDeskSync。

在 Mac「通用」打开 iPhone 联动。在 iPhone 设置可以检查双向连接、修改短暂离座、离开延迟、键鼠空闲，以及 Bark 总开关、亮屏通知、熄屏通知。修改时等待 Mac 确认后再继续。设置只写入对应字段，蓝牙配对和回座条件仅在 Mac 上修改。

手机远程锁定后不会靠近自动解锁，后续的自动锁屏仍按原规则处理。

## Face ID 远程解锁

1. 在 Mac 上配置本地登录凭据、辅助功能和允许时段。打开 iPhone「设置 → Mac 安全 → 申请此 Mac 的访问权限」。
2. 在 Mac「通用 → iPhone 联动」核对两端配对码，完全一致才允许。每台 Mac 只信任一部手机。此配对独立于 C3 蓝牙绑定。
3. Mac 锁定后，在 iPhone 工位页点「Face ID 解锁 Mac」。每次操作需重新验证面容，不接受手机密码回退。仅适用于当前用户已登录的本机锁屏。允许时段内可异地解锁，操作前请确认工位周围安全。
4. 点击「Mac 安全 → 编辑解锁设置」可修改开关、北京时间、重复星期和特殊日期，保存时统一验证 Face ID。关闭此开关仍可手动远程解锁。要撤销远程权限，在 Mac 点击「撤销授权」。更换手机或重新录入面容后需重新配对。

手机使用 Secure Enclave 签名，Mac 按本机保存的公钥、会话随机值、操作内容、目标和时效验签。受保护的指令有效期 25 秒，超时请先查看 Mac 状态。

两端通过 iCloud 键值存储交换设备状态、最多 40 条筛选过的动态及指令，不传输密码或 Bark 密钥。关键状态变化时发布，平稳时约 45 秒刷新。超过 150 秒的快照暂停操作，普通指令有效期 60 秒，拒绝重复、乱序、错误目标及本次启用前的请求。网络或 iCloud 延迟可能导致超时。请以 Mac 实际回执为准。更换 iCloud 账户前请关闭联动。

原生通知需要 App 运行，Bark 仍由 Mac 发送。

## 后台通知开发构建

在 Apple 开发者后台将两个 App ID 关联至 Phone/Phone.entitlements 指定的同一 CloudKit 容器，刷新描述文件。在开发环境建立 DeskAlert 类型和 message 字符串字段。两个目标保留原有编译条件并增加 CLOUD_PUSH，分别改用 Phone/Phone.entitlements 和 Mac/Link.entitlements。iOS 重新开启原生通知以创建私人库订阅。此选项把设备名、屏幕事件与北京时间写入私有库，记录持续保留。需验证真机后台推送，正式分发前需部署生产架构。

## 检查

运行 test.sh 验证 Mac 逻辑，使用 swiftc Link/Desk.swift Tests/PhoneLink.swift -o private/PhoneLinkTest 编译后运行验证快照与指令时效。
