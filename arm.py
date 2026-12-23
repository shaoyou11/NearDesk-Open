Import("env")
import os
env.PrependENVPath("PATH",os.path.join(env.subst("$PROJECT_DIR"),"private/riscv32-esp-elf/bin"))
with open(os.path.join(env.subst("$PROJECT_DIR"),"VERSION")) as version:
    env.Append(CPPDEFINES=[("DESK_VERSION",env.StringifyMacro(version.read().strip()))])

# Keep local PlatformIO dependency paths out of firmware diagnostics.
home = os.path.expanduser("~") + os.sep
env.Append(CCFLAGS=["-ffile-prefix-map=" + home + "=", "-fmacro-prefix-map=" + home + "="])
