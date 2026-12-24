# ESP32-C3 固件

[下载 1.5.6 固件 ZIP](1.5.6/NearDesk-C3-1.5.6.zip) · [SHA-256](1.5.6/SHA256SUMS) · [源代码](../src/main.cpp) · [分区表](../layout.csv)

本包由仓库源码重新编译，已去除本机主目录前缀。包内仅包含 3 个镜像，无设备备份、配对记录或 NVS 镜像。构建号沿用根目录的 VERSION。已正常工作的 C3 不必为升级手机或 Mac 应用重新刷写。

## 刷写前

使用 4 MB ESP32-C3、原生 USB 和支持数据传输的线。固件以 ESP32-C3-DevKitM-1 为构建目标，DIO，40 MHz。请确认芯片、容量和分区表，其他型号不要直接套用。退出 NearDesk 和串口监视器，备份板上原有数据，备份文件请勿提交到仓库。

将压缩包和 SHA256SUMS 下载至同一目录，在终端执行以下命令。校验失败时停止。

```sh
shasum -a 256 -c SHA256SUMS
unzip NearDesk-C3-1.5.6.zip -d NearDesk-C3-1.5.6
cd NearDesk-C3-1.5.6
ls /dev/cu.usbmodem*
```

## 写入地址

| 文件 | 偏移 | 用途 |
| --- | --- | --- |
| bootloader.bin | 0x0000 | 引导程序 |
| partitions.bin | 0x8000 | 分区表 |
| firmware.bin | 0x10000 | 工位感知程序 |

以下为 esptool 4.x 示例。将端口改为本机实际设备。首次刷入会覆盖原引导程序、分区表和应用，已有其他项目的板子请先确认备份。

```sh
python3 -m venv .flash
.flash/bin/python -m pip install 'esptool>=4,<5'
PORT=/dev/cu.usbmodemXXXX
.flash/bin/python -m esptool --chip esp32c3 --port "$PORT" write_flash \
  0x0 bootloader.bin 0x8000 partitions.bin 0x10000 firmware.bin
```

如果已经运行 NearDesk 且分区表一致，只更新应用即可。不要执行全片擦除，配对数据位于 0x3D0000 的 NVS 分区。

```sh
.flash/bin/python -m esptool --chip esp32c3 --port "$PORT" write_flash 0x10000 firmware.bin
```

重新插拔后打开 Mac 端「设备」，核对 C3 连接、固件版本和广播采样。仅未绑定的板子需要开启 3 分钟配对，再从 iPhone 的蓝牙设置选择 Desk C3。相同硬件配置下，Mac 端查找原生 USB 串口，速率为 115200。

## 自行构建

在仓库根目录使用 Python 3.12 和 PlatformIO。Apple 芯片 Mac 可用随附脚本准备工具链。

```sh
python3.12 -m venv .venv
.venv/bin/python -m pip install platformio
.venv/bin/python tools/toolchain.py
.venv/bin/pio run -e desk
```

产物位于 `.pio/build/desk/`。分发前检查本地绝对路径，勿把整片闪存读回文件当作固件上传。
