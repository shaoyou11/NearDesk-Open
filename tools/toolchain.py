"""Prepare the native Apple silicon GCC build listed in ESP-IDF 4.4.7."""
import hashlib
from pathlib import Path
import platform
import subprocess

if platform.system() == "Darwin" and platform.machine() == "arm64":
    archive = Path("private/arm.tar")
    archive.parent.mkdir(exist_ok=True)
    url = 'https://github.com/espressif/crosstool-NG/releases/download/esp-2021r2-patch5/riscv32-esp-elf-gcc8_4_0-esp-2021r2-patch5-macos-arm64.tar.gz'
    digest = '6e03f2ab1f145be13f8890c6de77b53f52c7bffe3d9d5824549db20298f5ba91'
    if not archive.is_file() or hashlib.sha256(archive.read_bytes()).hexdigest() != digest:
        subprocess.run(["curl", "-fsSL", "--retry", "3", "-o", str(archive), url], check=True)
    if hashlib.sha256(archive.read_bytes()).hexdigest() != digest:
        raise SystemExit("工具链校验未通过")
    subprocess.run(["tar", "-xf", str(archive), "-C", "private"], check=True)
