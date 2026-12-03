# α7C 一代 FW 2.03 机内 LOOK 滤镜完整指南

适用机型：索尼 ILCE-7C（α7C 一代）
适用固件：**2.03**，版本串 `39119_08.2026013101`
实测状态：18 档 LOOK 机内翻页切换、强度 10%–100% 调节、开关机自动恢复，均已通过
性质：**纯内存注入 + 内核模块**，不写 flash，拔电池即回原厂

![α7C 机内 LOOK 浮层实拍](docs/overlay.jpg)

*实机拍摄：左侧 18 档列表、右上「离开」、底部强度条（100%），背后是实时取景。*

> **风险提示**：本项目修改相机运行时内存并加载第三方内核模块，属于非官方行为，可能失去保修、触发异常甚至使设备无法启动。所有操作由使用者自行判断和承担。请先完成整盘备份。
>
> **致谢**：浮层交互与 18 档设计来自 [harrisonzhenghanyu-web/a7c-look-picker](https://github.com/harrisonzhenghanyu-web/a7c-look-picker)；相机 shell 通道来自 [dino2048/zv-e10-toolkit](https://github.com/dino2048/zv-e10-toolkit)；2.03 适配、自包含库与强度滑条为本项目新增。
>
> **许可**：原创部分 MIT（见 LICENSE）。`zvc_fl4_203.ko`、`zvc_all_sel1.elf` 为索尼固件衍生物，版权归索尼，仅为可复现而附带。

## 目录结构

```
bin/      ui_self9.so  payload_ui7.bin  hook4.bin
          zvc_fl4_203.ko  zvc_all_sel1.elf  lookctl  look.conf
autoexec/ autoexec_deploy_a7c.sh   开机自动部署
tools/    build_autoexec_a7c.py    从本机库生成 a7c-autoexec.so
提示词-AI复现.txt                  交给 AI Agent 的复现指令
SHA256SUMS.txt                     全部文件校验值
```

---

## 一、这套东西由什么组成

```
zvc_fl4_203.ko        内核模块，接管图像处理的 LOOK 混合（2.00 模块按 2.03 符号表修正）
zvc_all_sel1.elf      把 18 套 LOOK 参数写进模块
lookctl               应用默认档位（look.conf：slot=1 strength=10）
ui_self9.so           自绘浮层库：左侧档位列表 + 底部强度条，通过 write(0x7E5D) 调模块
payload_ui7.bin      注入到 im.elf 内存的小载荷：解析 libdl 基址 → dlopen 浮层库 → attach
hook4.bin            4 字节钩子 79 f3 5a da，改 WidgetSystem::postMouseRelease 的 bl
autoexec_deploy_a7c.sh 开机脚本：自动完成上面全部部署
```

运行时链路：

```
触摸屏幕 → postMouseRelease（钩子） → 载荷 → dlopen(/tmp_bt/a7c-look-ui5.so)
        → dlsym Sony 符号 → 建图层/控件/ticker → 点档位 → write(0x7E5D) → 模块换 LOOK
```

---

## 二、先决条件与安全边界

1. **必须先做整盘备份**。没有可验证的备份不要往下走。备份范围至少包含 `nflasha`（1.95 GB 左右），并记录 SHA256。
2. 只适用于 2.03。2.00 的地址表完全不同，混用必砖。
3. 所有写入都发生在内存：`/proc/162/mem` 的 cave 与代码段。断电即消失。
4. 唯一落到 flash 的是：`/setting/zvc/` 下的工具与库、`/etc` 与 `/tmp` 下的自启文件。这些都可以删除。
5. 出问题第一动作：**拔电池**。不要反复插拔 USB、不要连续点击屏幕。

---

## 三、准备 root shell

用 `dino2048/zv-e10-toolkit`（作者已适配 α7C）建立 Jiritsu 服务会话：

- Windows 安装 Zadig，把相机的 `USB\VID_054C&PID_0D29` 绑定到 libusbK
- 相机菜单把 USB 连接方式设为电脑遥控/PC Remote，允许 USB 控制
- 设置环境变量后运行工具，进入后可执行单行命令（每条 ≤200 字符）
- 上传目录固定 `/setting/zvc/`，单文件 ≤65,536 B

进入后先确认身份与目标进程：

```sh
id; cat /proc/uptime; ps | busybox grep im.elf
```

正常应为 uid=0，`im.elf` PID **162**（多次重启实测固定）。

---

## 四、2.03 固定地址（写入前必须逐项核对）

| 项目 | 值 |
|---|---|
| `libObj.so` base | `0x063bd000` |
| 钩子 VA | `0x69D551C`（十进制 110,974,236，dd seek 27,743,559） |
| 钩子原字节 | `ff f7 42 ff` |
| 钩子新字节 | `79 f3 5a da` |
| cave VA | `0x754E9D4`（十进制 123,005,396） |
| `sys_getInstance` | `0x69D4025` |
| 派发函数 | `0x69D53A5` |
| `libdl` 偏移 | `dlopen 0xbb1`、`dlsym 0xc49`（基址每次启动随机） |

核对命令：

```sh
busybox grep libObj /proc/162/maps
busybox dd if=/proc/162/mem bs=4 skip=27743559 count=1 2>/dev/null | busybox xxd
```

必须看到 `ff f7 42 ff` 才能打补丁；不是这个值说明固件版本或进程不对，立即停止。

---

## 五、首次手动部署（逐条执行）

```sh
mkdir -p /tmp_bt
a=ins;b=mod;$a$b /setting/zvc/zvc_fl4_203.ko
/setting/zvc/zvc_all_sel1.elf
/setting/zvc/lookctl
cp /setting/zvc/ui2_self.so /tmp_bt/a7c-look-ui5.so
dd if=/setting/zvc/payload_ui7.bin of=/proc/162/mem bs=1 seek=123005396
dd if=/setting/zvc/hook4.bin of=/proc/162/mem bs=4 seek=27743559
```

说明：

- `a=ins;b=mod;$a$b` 是把 `insmod` 拆成两段，绕过命令过滤器对模块加载的拦截
- 上传到相机时把 `ui_self9.so` 改名成 `ui2_self.so`（脚本按这个名字取）
- 载荷里的库路径写死为 `/tmp_bt/a7c-look-ui5.so`；换库版本时必须同时改载荷 `0x200` 处的路径字符串，否则 `dlopen` 会命中旧缓存

回读验证：

```sh
busybox dd if=/proc/162/mem bs=1 skip=123005396 count=688 2>/dev/null | busybox sha256sum
busybox dd if=/proc/162/mem bs=4 skip=27743559 count=1 2>/dev/null | busybox xxd
```

应分别为 `d768683a…` 与 `79 f3 5a da`。

---

## 六、使用

1. 半按快门一次（激活触摸）
2. 轻触屏幕一次（点火，触发钩子）
3. 长按 MENU 约 2 秒（呼出/关闭浮层）
4. 左侧点档位；「上一页 / 下一页」翻 18 档；底部滑条调强度 10%–100%
5. 「离开」在右上内侧（x 512–588、y 44–72）

注意：

- **插着 USB 时相机进服务模式，实时取景会挂起**，看起来像“没画面”，拔线才恢复
- 相机蓝牙必须开着，否则菜单唤不出（作者 README 明确要求）
- 屏幕四边约 20px 是触摸死区，按钮不要贴边

---

## 七、开机自启（开关机、拔电池都自动恢复）

相机 `/etc`、`/tmp`、`/setting` 都是独立的可写 vfat 分区，断电不丢；只有 `/tmp_bt` 是内存盘。利用相机自身的 `ld.so.preload`：

- `/etc/ld.so.preload` 写入一行 `/tmp/a7c-autoexec.so`
- `a7c-autoexec.so` 是一个把构造函数改成「执行 `/tmp/autoexec.sh`」的相机库副本，启动约 21 秒时运行一次
- `/tmp/autoexec.sh` 即 `autoexec_deploy_a7c.sh`：等 `im.elf` 出现并加载 `libObj.so`，然后完成模块、18 档、拷库、载荷、钩子全部步骤
- 实测时间线：`deploy_start 21.52` → `deploy_done 22.96`

### 生成 a7c-autoexec.so（必须用自己相机里的库）

本包不附带这个文件（它是索尼库的修改副本，不适合二次分发）。用 `tools/build_autoexec_a7c.py` 从你自己相机里的 `/usr/lib/libAK8975.so` 生成：

```sh
# 相机上取出原库（约 45 KB），base64 回传到电脑
busybox dd if=/usr/lib/libAK8975.so bs=1 count=65536 2>/dev/null | busybox base64
```

```powershell
pip install keystone-engine
python tools\build_autoexec_a7c.py libAK8975.so a7c-autoexec.so --marker
```

然后把生成物上传到 `/setting/zvc/a7c-autoexec.so`，在相机上：

```sh
busybox cp /setting/zvc/a7c-autoexec.so /tmp/a7c-autoexec.so
echo /tmp/a7c-autoexec.so > /etc/ld.so.preload
busybox sync
```

重启验证 `/etc/a7c-boot.log` 是否新增一行。`build_autoexec_a7c.py` 自带 killswitch：`/mnt/disable_hook`、`/mnt/disable.txt`、`/tmp/disable_hook` 任一存在时构造函数直接返回，方便排错。

日志：

- `/tmp/a7c-boot-deploy.log`：每次开机部署各步
- `/etc/a7c-boot.log`：构造函数是否执行

关闭自启：

```sh
: > /etc/ld.so.preload
busybox rm -f /tmp/autoexec.sh
```

重启即恢复原厂启动流程。

---

## 八、自己编译浮层库（可选）

源码基于 `harrisonzhenghanyu-web/a7c-look-picker`，改成自包含版本。关键点：

1. **不能依赖相机 glibc 2.11 的 PLT**
   zig/lld 生成的 ARM PLT 在这台机器上不会被重定位（GOT 槽停留在 PLT0），`RTLD_NOW`、`BIND_NOW` 都无效。解决办法是库内不导入任何 libc/libdl 符号：

   - 系统调用全部内联 `svc`（gettid 224、open 5、write 4、fsync 118、close 6、clock_gettime 263、mmap 192）
   - 自实现 `memcpy/memset/calloc/snprintf` 与 `__aeabi_*` 别名
   - `dlsym` 由载荷把真实地址作为第三个参数传进 `a7c_look_attach_v1(system, tid, dlsym_fn)`

2. **必须关闭 NEON**
   α7C 是 Cortex-A5，没有 NEON。zig 默认给 armhf 开 NEON，`look_menu_init` 会生成 `vmov.i32 q8 / vst1.32`，一执行就 SIGILL（表现像“写 .bss 崩溃”）。

   编译参数必须带：

   ```
   -target arm-linux-gnueabihf -mcpu=cortex_a5-neon -mfpu=vfpv3-d16 -mfloat-abi=hard
   ```

   `-mno-neon` 会被 zig 拒绝，只有 `-mcpu=cortex_a5-neon` 这种原生写法有效。

3. 构建顺序：

   ```
   先 -fPIC -Os -ffunction-sections -fdata-sections -c 分别编译
   再 -shared -nostdlib -Wl,--gc-sections -Wl,--strip-all -Wl,--version-script=ui.map 链接
   ```

   产物应为：无 `DT_NEEDED`、无 `.rel.plt`、只有相对重定位、flags `0x5000400`（硬浮点）。体积约 12 KB。

4. 载荷字符串必须放在代码之后（本版固定在 `0x200` 起）。代码 360 B 左右，若字符串还留在 `0x100`，`open` 会打开代码字节、`dlopen` 路径是垃圾，表现为“点了没反应但状态字变了”。

---

## 九、排错

| 现象 | 位置 | 含义 |
|---|---|---|
| 点按无反应 | `/tmp/u.log` 只有 `A` | 钩子没打上或没触发 |
| 点按后相机重启 | `/tmp/u.log` 停在 `1/2/3` | 载荷崩，多为 libdl 基址或字符串偏移 |
| 浮层不出 | `/setting/zvc/att.log` 停在 `S` | 载荷没调进 attach |
| 停在 `0..A` 某个字母 | 同上 | 对应第 N 个 Sony 符号 dlsym 失败 |
| 停在 `K` | 同上 | `getInstance` 或 `look_menu_init` 崩（先查 NEON） |
| 停在 `C/L/W/V` | 同上 | 建图层/控件/vtable 校验失败 |
| 界面出来但档位无效 | 读 `a7c_look_dbg_v1[4]` | `lay_slot` 返回值，0 才是成功；非 0 说明模块没加载 |
| 有界面没画面 | 屏幕 | USB 还插着，服务模式挂起了实时取景 |

模块状态：

```sh
busybox lsmod | busybox grep zvc
```

应显示 `zvc_fl4 ... [permanent]`。

---

## 十、恢复原厂

1. 关闭自启（见第七节）
2. 删除 `/setting/zvc/` 下本套文件（可选）
3. 拔电池 10 秒再装回

内存补丁、cave、浮层全部消失，不涉及 flash 修复。

---

## 十一、给 AI Agent 的复现提示词

把下面整段交给一个有 shell/文件工具、能操作 USB 设备的 Agent，并把本包与相机一起提供：

```
任务：在索尼 α7C 一代、固件 2.03（版本串必须为 39119_08.2026013101）上，部署机内 LOOK 浮层与强度滑条。
已有材料：本 kit（ui_self9.so / payload_ui7.bin / hook4.bin / zvc_fl4_203.ko / zvc_all_sel1.elf / lookctl / look.conf / autoexec_deploy_a7c.sh）。

硬性约束：
1. 任何写操作前，先确认已完成整盘备份并校验 SHA256；没有备份不得继续。
2. 只允许内存注入，不得写 /usr、不得替换系统库、不得刷 flash。
3. 每次写内存前先回读原字节；钩子点必须是 ff f7 42 ff，否则立即停止并报告。
4. 每一步写完后必须回读校验（cave 688 字节 sha256、钩子 4 字节 xxd）。
5. 出现相机重启、黑屏、无响应，立即停止操作并提示用户拔电池，不要连续重试。
6. 不得请求用户确认风险，用户已选择完全访问并自担风险；但必须主动执行上述验证。

执行顺序：
A. 建立 root shell（zv-e10-toolkit / Jiritsu），确认 uid=0、im.elf PID=162。
B. 采集：cat /proc/uptime；grep libObj /proc/162/maps；回读钩子 4 字节。
C. 加载模块：用 a=ins;b=mod;$a$b 拆分命令加载 zvc_fl4_203.ko；运行 zvc_all_sel1.elf、lookctl；lsmod 确认。
D. 部署浮层：上传 ui_self9.so 为 /setting/zvc/ui2_self.so；复制到 /tmp_bt/a7c-look-ui5.so；写 payload 到 cave 123005396；写 hook 到 seek 27743559；逐项回读。
E. 让用户执行：半按快门 → 轻触屏幕 → 长按 MENU 2 秒；读 /tmp/u.log 与 /setting/zvc/att.log 判断 attach 进度。
F. 验证换档与强度：用户点不同档位、拖强度条，确认画面变化；读 a7c_look_dbg_v1[4] 应为 0。
G. 开机自启：把 autoexec_deploy_a7c.sh 放到 /tmp/autoexec.sh；确认 /etc/ld.so.preload 指向 /tmp/a7c-autoexec.so；重启后读 /tmp/a7c-boot-deploy.log，应出现 deploy_start≈21s、deploy_done≈23s。
H. 交付：输出所有文件 sha256、地址表、日志片段、关闭自启的方法。

验收标准：
- 冷启动后不接电脑，半按快门+轻触+长按 MENU 能呼出浮层
- 点档位画面变化，强度条两端有差异
- 钩子回读为 79 f3 5a da，模块 lsmod 可见
- 全程无相机重启、无黑屏
```

---

## 十二、踩坑记录（省时间用）

- 2.03 的 `libdl` 基址每次启动随机，但 `dlopen/dlsym` 偏移固定（0xbb1/0xc49），必须运行时解析
- 载荷字符串偏移错位会表现为“状态字变了但没日志、界面不出”
- zig/lld 的 PLT 在这台 glibc 2.11 上不重定位，带外部符号的库必崩
- `.bss` 用静态大池会崩在 `look_menu_init`，改用 mmap 分配器后 `.bss` 只剩 0x770
- Cortex-A5 无 NEON，必须 `-mcpu=cortex_a5-neon`
- 触摸按钮原来按整行 y 判定，滑条附近会误触“离开”；改成 x/y 双限定并向内缩 20px 以上
- `busybox reboot` 被命令过滤器拒绝，重启只能手动关机/拔电池
