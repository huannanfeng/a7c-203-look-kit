# α7C 一代 FW 2.03 机内 LOOK 滤镜完整指南

适用机型：索尼 ILCE-7C（α7C 一代）
适用固件：**2.03**，版本串 `39119_08.2026013101`
实测状态：**18 档 LOOK** 机内翻页切换、强度 10%–100% 调节、开关机自动恢复，均已通过（含闪存版缩写档名）
性质：**内存注入 + 内核模块 + 开机自动部署**；落到闪存的只有 `/setting/zvc/` 下的工具库和 `/etc`、`/tmp` 里几个可删的小文件，随时能恢复原厂

![α7C 机内 LOOK 浮层实拍](docs/overlay.jpg)

*实机拍摄：左侧档位列表、右上「离开」、底部强度条（100%），背后是实时取景。*

> **风险提示**：本项目修改相机运行时内存并加载第三方内核模块，属于非官方行为，可能失去保修、触发异常甚至使设备无法启动。所有操作由使用者自行判断和承担。请先完成整盘备份。
>
> **致谢**：浮层交互与档位设计来自 [harrisonzhenghanyu-web/a7c-look-picker](https://github.com/harrisonzhenghanyu-web/a7c-look-picker)；`luts/` 里两版重调包的数据来自 [waisiwei17/sony-a7c-open-plugin](https://github.com/waisiwei17/sony-a7c-open-plugin)；相机 shell 通道来自 [dino2048/zv-e10-toolkit](https://github.com/dino2048/zv-e10-toolkit)；2.03 适配、自包含库、强度滑条、熔断机制为本项目新增。
>
> **许可**：原创部分 MIT（见 LICENSE）。`zvc_fl4_203.ko`、`zvc_all_sel1.elf` 为索尼固件衍生物，版权归索尼，仅为可复现而附带。18 档滤镜数据来自上游 `a7c-look-picker`，`luts/` 里 11 档重调数据来自上游 `sony-a7c-open-plugin`，均按 PolyForm Noncommercial 1.0.0 分发（仅限非商业用途），署名与条款见 `NOTICE` 与 `LICENSES/`。

---

## 本次更新（v11k 脚本 / 左边缘侧滑呼出 / 时钟修正）

五条：

1. **左边缘右滑也能呼出浮层** —— 机背屏最左 120 px 起手、横向走够 90 px、纵向漂移不超过 60 px、600 ms 内完成即呼出；与「长按 MENU 两秒」并存，两者走同一条打开路径。起手区最早定 40 px，实测手指落点普遍落在 x=47~67（60 Hz 轮询抓不到第一像素），永远判不进去，故放宽到 120。
2. **浮层时钟修正（这次最关键的 bug）** —— `now_ms()` 按 64 位 `timespec` 去收内核返回的 32 位结构，毫秒被截成整秒：tick 节流退化成 1 fps，长按判定的 250 ms 采样间隔永远超时，于是「attach 全过、控件都建好、就是呼不出来」。改用 8 字节 `{int sec; int nsec;}` 布局后，长按与侧滑才同时恢复。
3. **去掉了标题左侧那条橙色短线** —— 就是「创意 LOOK」左上角那条 54×3 的装饰条，现在停在屏幕外不参与绘制；标题、档位、强度条、离开键都没动。
4. **启动脚本 v11j → v11k** —— 三处加固，部署结果不变：
   - **钩子前置校验**：打补丁前先读 `0x69D551C` 那 4 字节，只认 `fff742ff`（2.03 原厂指令）或 `79f35ada`（本方案已注入）；其它值一律判为「固件变了/地址错了」，整个 UI 段跳过并记 `hook_unknown`，绝不在未知指令上覆盖字节。这条正是防「升级固件后写错地址」的。
   - **触摸后才算验收**：打完补丁不再立刻删 `ui_try.flag`，而是记下 `sw.log` 基线，等第一次触摸（文件增长）后再等 8 秒确认 `im.elf` 还活着，才写 `ui_touch_ok`。下次开机若标志还在且没有 `ui_touch_ok`：日志比基线大 = 上次死在触摸上，计一次失败（3 次永久停用）；日志没变化 = 上次根本没摸屏幕，不计失败。原来看门狗只覆盖「开机 3 秒内」，而浮层真正加载发生在第一次触摸，所以「触屏即崩」以前永远记不到账。
   - **preload 体检放宽 + `sw.log` 封顶**：同时接受 autoexec 路线 21 字节与 S1 路线 30 字节的 preload 行，`sw.log` 超 64 KB 自动清空。
5. **`ld.so.preload.bak` 语义修正** —— 备份改成 0 字节空文件，代表「没注入的原厂状态」。以前的 `.bak` 里存的是注入行本身，误当恢复文件拷回去等于白恢复。

> **升级注意**：`ui_self24.so` 与 `autoexec_deploy_a7c.sh` 都要换。只换库不换脚本，`ui_try` 验收还是老逻辑；只换脚本不换库，则没有 `sw.log` 增长，验收会一直判「没摸过屏幕」（不会报错，但也拿不到触摸后的结论）。

> 上一版内容（v3.6 滤镜包 / v11j 脚本 / 档名缩写）见 git 历史；完整更新记录见 [CHANGELOG.md](CHANGELOG.md)。

---

## 刷写前必读（先看完这一节再动手）

### 必须做到的六件事

1. **先整盘备份**。备份 `nflasha`（1.95 GB）并核对 SHA256。没有可验证的备份，不要往下走。
2. **电量要够**。满电或接近满电再刷。`/etc` 和 `/tmp` 共用一块 12 MB 的 vfat（`nflasha10`），写到一半断电是这套方案里**唯一真能导致开不了机**的路径。
3. **不要在开机后 30 秒内关机**。这几十秒正是部署脚本在写盘的时候，同上。
4. **一次只改一处**。改完立刻回读校验（钩子 4 字节必须 `79 f3 5a da`，cave 688 字节对 sha256）。不对就停，不要"再试一次"。
5. **不要升级固件**。升到 2.04 之后地址表、ko 版本全部失效，而 `/etc/ld.so.preload` 还在，会变成"每次开机加载一个对不上的补丁"。要升级，先按第十节第 3 层关掉自启。
6. **关机后别压到屏幕**。这台机器的"关机"是挂起到内存，触摸面板仍然带电，碰一下就会把它唤醒（耗电、镜头会伸出来）。

### 出现异常的第一动作

**拔电池，等 10 秒。** 不要反复插拔 USB，不要连续点屏幕，不要在未知状态下重复刷写。

### 回滚速查（完整说明见第十节）

| 想回到 | 命令 | 生效时机 |
|---|---|---|
| 上一版 UI 布局 | `cp -f /setting/zvc/ui_self20.ui23.bak /setting/zvc/ui_self20.so` | 重启 |
| 原厂 UI | `rm -f /setting/zvc/ui_self20.so` | 重启 |
| 上一版启动脚本 | `cp -f /tmp/autoexec.sh.v11h /tmp/autoexec.sh` | 重启 |
| 本次先不加载（临时熔断） | `touch /tmp/disable_hook` | 下次开机 |
| 停用开机自启 | `: > /etc/ld.so.preload` | 重启 |
| 彻底恢复原厂 | `: > /etc/ld.so.preload; rm -f /tmp/autoexec.sh` | 重启 |
| 熔断锁死后解锁 | `rm -f /setting/zvc/ko_blocked.flag` | 重启 |

> 注：`ui_self20.ui23.bak` 是作者机上的上一版备份，新装机不会自带；没有这个文件就直接用下一行「原厂 UI」那条。

以上命令**全部只动可删文件，不碰固件分区**，每一步都能单独回退。

---

## 目录结构

```
bin/      ui_self24.so  payload_ui14.bin  hook4.bin
          zvc_fl4_203.ko  zvc_all_sel1.elf  lookctl  look.conf
luts/     另外两版滤镜包（waisiwei17 重调 / 重调+哈苏）+ 选版说明
autoexec/ autoexec_deploy_a7c.sh   = v11k 开机自动部署脚本（含四道闸）
data/     looks-v3-cn.bin          上游 18 档源包（转档前，便于校验）
docs/     说明、实拍图与 18 档对照表
tools/    build_autoexec_a7c.py    从本机库生成 a7c-autoexec.so
NOTICE / LICENSES/                 第三方数据署名与许可全文
提示词-AI复现.txt                  交给 AI Agent 的复现指令
SHA256SUMS.txt                     全部文件校验值
```

---

## 滤镜包可选版本（3 选 1）

`zvc_all_sel1.elf` 里只有颜色参数，档名在浮层库里，所以**换包不用换库**。默认装第 1 版，另外两版在 `luts/`：

| # | 文件 | 里面是什么 | 与默认版的差别 |
|---|---|---|---|
| 1 | `bin/zvc_all_sel1.elf` | 上游 a7c-look-picker 的 v3 中文包转 2.03，18 档全换 | — |
| 2 | `luts/2-waisiwei17-11档.elf` | 默认版 + 11 档换 waisiwei17 重调数据 | 槽 0–7、9、11、12 |
| 3 | `luts/3-waisiwei17-11档-哈苏.elf` | 第 2 版 + 槽 13 换自研哈苏 | 槽 0–7、9、11–13 |

选哪版、怎么刷、怎么回退、许可与坑，见 [`luts/README.md`](luts/README.md)。两句话版：求稳用第 1 版（多日实拍、也是相机里 `bak_20261210` 的内容）；想要 waisiwei 的味道用第 3 版（档名对得上，是相机当前在用的）。第 2 版是第 3 版前身，槽 13 参数是徕卡 M9 但库显示「哈苏」，仅作对照。

> 想回到动刀之前的样子（关掉 18 档）不需要换包：停掉注入就完全是原厂，见上方「回滚速查」。改造前那张参数表不随包提供，需要时在 git 历史 `61f20f1` 里取。

---

## 一、这套东西由什么组成

```
zvc_fl4_203.ko        内核模块，接管图像处理的 LOOK 混合（2.00 模块按 2.03 符号表修正）
zvc_all_sel1.elf      把 18 套 LOOK 参数写进模块
lookctl               应用默认档位（look.conf：slot=1 strength=10）
ui_self24.so          自绘浮层库：档位列表 + 强度条，通过 write(0x7E5D) 调模块
payload_ui14.bin      注入到 im.elf 内存的小载荷：解析 libdl 基址 → dlopen 浮层库 → attach
hook4.bin             4 字节钩子 79 f3 5a da，改 WidgetSystem::postMouseRelease 的 bl
autoexec_deploy_a7c.sh v11k 开机脚本：自动完成上面全部部署 + 四道闸
```

运行时链路：

```
触摸屏幕 → postMouseRelease（钩子） → 载荷 → dlopen(/tmp_bt/a7c-look-ui12.so)
        → dlsym Sony 符号 → 建图层/控件/ticker → 点档位 → write(0x7E5D) → 模块换 LOOK
```

开机阶段只往内存写 688 B 载荷 + 4 B 钩子，**不 dlopen 浮层库、不建任何控件**；浮层库是在第一次触摸（抬手那一刻）才被加载进 `im.elf`。所以「开机完成但你什么都没碰」时，浮层等于不存在——系统最脆弱的开机阶段完全不碰界面代码。

---

## 二、这套东西改了哪里（安全边界）

**只改内存的**：浮层本体、cave 补丁（688 B）、钩子（4 B）——全在 `im.elf` 的地址空间里，断电即消失，每次开机由脚本重新打一遍。

**落到闪存的**（都可删、随时回退）：

- `/setting/zvc/` 下的工具与库（约 150 KB）
- `/etc/ld.so.preload` 一行（21 B）
- `/tmp/a7c-autoexec.so` 与 `/tmp/autoexec.sh`（约 49 KB）

**从不触碰的**：bootloader、分区表、`/`（nflasha7，只读）、`/usr`（nflasha15，只读）、`/system`（nflasha3）。这是"真砖概率很低"的根本原因。

**版本边界**：只适用 2.03（`39119_08.2026013101`）。2.00 的地址表完全不同，混用必砖。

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

## 五、开机自启与四道闸（v11k，重点）

### 5.1 自启链路

相机 `/etc`、`/tmp`、`/setting` 都是独立的可写 vfat 分区，断电不丢；只有 `/tmp_bt` 是内存盘。利用相机自身的 `ld.so.preload`。同一份部署脚本，两条自启路线都能用：

**autoexec 路线（本包默认）**

- `/etc/ld.so.preload` 写入一行 `/tmp/a7c-autoexec.so`（21 字节）
- `a7c-autoexec.so` 是把构造函数改成「执行 `/tmp/autoexec.sh`」的相机库副本，启动约 21 秒时运行
- `/tmp/autoexec.sh` 即 `autoexec_deploy_a7c.sh`：等 `im.elf` 起来，然后完成模块、参数、拷库、载荷、钩子
- 实测时间线：`deploy_start 21` → `deploy_done 21`

**S1 路线（作者机上的现役形态）**

- `/etc/ld.so.preload` 一行 `/setting/zvc/a7c_s1_launch.so`（30 字节），开机约 21 秒派生 `/setting/zvc/s1_boot.sh`
- `s1_boot.sh` 先做条件体检（`off` / `blocked` / `pending`、`im.elf` 是否起来、开机是否满 25 秒），再调用同一份 `a7c_deploy_v11j.sh`
- 与 autoexec 路线的差别：脚本常驻 `/setting`（`/tmp` 被清也不失效），并多一层 `pending`：上次没走完，这次先不注入
- 两条路线共用同一份脚本，脚本同时接受 21 / 30 字节的 preload 行

### 5.2 四道闸

脚本在关键动作前后写「尝试标记」，成功后立刻删掉。**如果某个动作把机器搞挂了，标记就会留在盘上**，下次开机看到标记就知道上次死在哪，直接跳过那一步。

| 闸 | 触发条件 | 触发后行为 | 恢复 |
|---|---|---|---|
| **ko 熔断** | 上次开机在 `insmod` 期间留下了 `ko_try.flag` | 整条滤镜链跳过（菜单还在，只是选档不变色，等同已验证的安全状态），失败计数 +1 | 失败一次下轮自动重试；连续 3 次才写 `ko_blocked.flag` 永久停用，删掉它即可再试 |
| **钩子校验** | 打补丁前读到 `0x69D551C` 的 4 字节，既不是 `fff742ff`（2.03 原厂指令）也不是 `79f35ada`（已注入） | 整个 UI 段跳过，滤镜链照常，记一行 `hook_unknown` | 说明固件版本或地址对不上：先关自启，再核对版本，不要硬来 |
| **UI 熔断（触摸后验收）** | 上次会话打完补丁后 `ui_try.flag` 还在，且 `sw.log` 比记录的基线 `ui_base` 大 | 本次跳过补丁、用原厂库（菜单消失但相机正常），失败计数 +1；连续 3 次写 `ui_blocked.flag` | 删 `ui_blocked.flag` 再试；若 `sw.log` 没长过，说明只是没摸屏幕，不计失败 |
| **完整性校验** | `ko` ≠ 14252 B / `ui_self20.so` ≠ 12880 B / `payload` ≠ 688 B / `hook4` ≠ 4 B | 对应的那一步直接不做，绝不带着半截文件去 `insmod` 或写内存 | 重新上传正确文件 |

另外几项常规体检：

- `zvc_all_sel1.elf` 必须是 40960 B 且可执行；被上传工具改成 644 时当场 `chmod 755` 并记 `exec_fix`（这是 12 月 5 日「颜色全掉」的真因）
- `/tmp_bt/a7c-boot-deploy.log` 超过 64 KB、`look-touch.log` 超过 256 KB、`sw.log` 超过 64 KB 自动清空
- `deploy-history.log` 超过 64 KB 自动清空，防止长期增长占满 `/setting`
- 每次开机检查 `/etc/ld.so.preload` 是 21 还是 30 字节，两者之外才记一条日志；原件只备份一次到 `/setting/zvc/ld.so.preload.bak`（0 字节 = 干净的原厂状态）
- 触摸验收只有两个新文件：`ui_base`（本次 `sw.log` 基线）和 `ui_touch_ok`（触摸后活满 8 秒才会出现），都极小、都可删

### 5.3 取证日志

```sh
cat /setting/zvc/deploy-history.log      # 跨开关机的时间线，关机不丢
cat /tmp_bt/a7c-boot-deploy.log          # 本次开机的原始输出，重启即清
```

每次被拉起都会追一行，带退出原因：`enter` / `deploy_start` / `ko_ok` / `ui_ok` / `ui_prev_ok` / `ui_prev_untouched` / `ui_died_on_touch` / `deploy_done` / `skip_ko` / `skip_ui_hook_unknown` / `ko_blocked` / `ui_blocked` / `exit_same` / `exit_lock`。

**判断是否正常**：一次正常开机应该有 `ko_ok`、`ui_ok`、`deploy_done` 三行。

`/setting/zvc/ui_try.flag` 在开机后**会一直留着**，这是设计——它在等「第一次触摸」来验收，不是故障。摸过屏幕且浮层正常，就会多一条 `ui_touch_ok`，标志自动消失。`ui_fail.n` 只有在真的死在触摸之后才会出现。

### 5.4 生成 a7c-autoexec.so（必须用自己相机里的库）

本包不附带这个文件（它是索尼库的修改副本，不适合二次分发）。用 `tools/build_autoexec_a7c.py` 从你自己相机里的 `/usr/lib/libAK8975.so` 生成：

```sh
# 相机上取出原库（约 45 KB），base64 回传到电脑
busybox dd if=/usr/lib/libAK8975.so bs=1 count=65536 2>/dev/null | busybox base64
```

```powershell
pip install keystone-engine
python tools\build_autoexec_a7c.py libAK8975.so a7c-autoexec.so --marker
```

然后上传到 `/setting/zvc/a7c-autoexec.so`，在相机上：

```sh
busybox cp /setting/zvc/a7c-autoexec.so /tmp/a7c-autoexec.so
echo /tmp/a7c-autoexec.so > /etc/ld.so.preload
busybox sync
```

`build_autoexec_a7c.py` 自带 killswitch：`/mnt/disable_hook`、`/mnt/disable.txt`、`/tmp/disable_hook` 任一存在时构造函数直接返回，方便排错。

### 5.5 关闭自启

```sh
: > /etc/ld.so.preload
busybox rm -f /tmp/autoexec.sh
```

重启即恢复原厂启动流程（`/setting/zvc/` 里的文件可以留着，不再被执行）。

---

## 六、首次手动部署（逐条执行）

```sh
mkdir -p /tmp_bt
a=ins;b=mod;$a$b /setting/zvc/zvc_fl4_203.ko
/setting/zvc/zvc_all_sel1.elf
/setting/zvc/lookctl
cp /setting/zvc/ui_self20.so /tmp_bt/a7c-look-ui12.so
dd if=/setting/zvc/payload_ui14.bin of=/proc/162/mem bs=1 seek=123005396
dd if=/setting/zvc/hook4.bin of=/proc/162/mem bs=4 seek=27743559
```

> **刷写过程中的三个停顿点**：① 写完钩子先回读，必须是 `79 f3 5a da` 才能继续；② 模块没出现在 `lsmod` 里就停下，不要反复 `insmod`；③ 出现黑屏、重启、无响应，拔电池，不要重试。

说明：

- `a=ins;b=mod;$a$b` 是把 `insmod` 拆成两段，绕过命令过滤器对模块加载的拦截
- 上传时把 `bin/ui_self24.so` 改名成 `/setting/zvc/ui_self20.so`（脚本按这个路径取；这个文件名是历史遗留，与构建编号无关）
- 载荷里的库路径写死为 `/tmp_bt/a7c-look-ui12.so`；换库版本时必须同时改载荷 `0x200` 处的路径字符串，否则 `dlopen` 会命中旧缓存

回读验证：

```sh
busybox dd if=/proc/162/mem bs=1 skip=123005396 count=688 2>/dev/null | busybox sha256sum
busybox dd if=/proc/162/mem bs=4 skip=27743559 count=1 2>/dev/null | busybox xxd
```

后一条必须为 `79 f3 5a da`。

---

## 七、使用

1. 半按快门一次（激活触摸）
2. 轻触屏幕一次（点火，触发钩子）
3. 长按 MENU 约 2 秒（呼出/关闭浮层）
4. 左侧点档位；「上一页 / 下一页」翻页；底部滑条调强度 10%–100%
5. 「离开」在右上角，原厂 100×54 尺寸

注意：

- **插着 USB 时相机进服务模式，实时取景会挂起**，看起来像"没画面"，拔线才恢复
- 相机蓝牙必须开着，否则菜单唤不出（作者 README 明确要求）
- 屏幕四边约 20px 是触摸死区，按钮不要贴边

---

## 八、自己编译浮层库（可选）

源码基于 `harrisonzhenghanyu-web/a7c-look-picker`，改成自包含版本。关键点：

1. **不能依赖相机 glibc 2.11 的 PLT**
   zig/lld 生成的 ARM PLT 在这台机器上不会被重定位（GOT 槽停留在 PLT0），`RTLD_NOW`、`BIND_NOW` 都无效。解决办法是库内不导入任何 libc/libdl 符号：

   - 系统调用全部内联 `svc`（gettid 224、open 5、write 4、fsync 118、close 6、clock_gettime 263、mmap 192）
   - 自实现 `memcpy/memset/calloc/snprintf` 与 `__aeabi_*` 别名
   - `dlsym` 由载荷把真实地址作为第三个参数传进 `a7c_look_attach_v1(system, tid, dlsym_fn)`

2. **必须关闭 NEON**
   α7C 是 Cortex-A5，没有 NEON。zig 默认给 armhf 开 NEON，`look_menu_init` 会生成 `vmov.i32 q8 / vst1.32`，一执行就 SIGILL（表现像"写 .bss 崩溃"）。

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

4. 载荷字符串必须放在代码之后（本版固定在 `0x200` 起）。代码 360 B 左右，若字符串还留在 `0x100`，`open` 会打开代码字节、`dlopen` 路径是垃圾，表现为"点了没反应但状态字变了"。

5. 改布局（标题/名称标签/按钮）不需要重编整库：`.text` 里都是 `movw/movt` 拼 32 位立即数，按 float 位模式定位后改 movt 的高 16 位即可，一次 3–10 字节。改完必须核对改动字节白名单与唯一性。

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
| 菜单在但选档不变色 | `/setting/zvc/deploy-history.log` 有 `skip_ko` / `ko_blocked` | 熔断生效了，删 `ko_blocked.flag` 再重启 |
| 菜单不见了 | 同上，有 `ui_blocked` | UI 熔断生效，删 `ui_blocked.flag` 再重启 |
| 有界面没画面 | 屏幕 | USB 还插着，服务模式挂起了实时取景 |

模块状态：

```sh
busybox lsmod | busybox grep zvc
```

应显示 `zvc_fl4 ... [permanent]`。

---

## 十、回滚与恢复原厂

按影响范围从小到大，分四层。每一层都只动可删文件，随时可以停。

### 第 1 层：只换回 UI，保留自启

```sh
# 回到上一版布局
cp -f /setting/zvc/ui_self20.ui23.bak /setting/zvc/ui_self20.so

# 或彻底用原厂库（浮层消失，其余步骤照常）
rm -f /setting/zvc/ui_self20.so
```

重启后生效。脚本发现 `ui_self20.so` 不在，会自动退回 `ui_self16.so`。

### 第 2 层：换回上一版启动脚本

```sh
cp -f /tmp/autoexec.sh.v11h /tmp/autoexec.sh
```

机上还留着 v7 / v7b / v10 / v11 / v11b … v11h 的阶梯备份，想退更早的版本按名字换即可。

### 第 3 层：停用自启（不删任何东西）

```sh
: > /etc/ld.so.preload        # 永久停用，重启后不再注入
```

或者只停下一次开机：

```sh
touch /tmp/disable_hook       # 下次开机前删掉这个文件即恢复
```

`/setting/zvc/` 里的文件可以原样留着，不会被加载。

### 第 4 层：彻底恢复原厂

```sh
: > /etc/ld.so.preload
busybox rm -f /tmp/autoexec.sh
```

可选：删掉 `/setting/zvc/` 下本套文件。然后拔电池 10 秒装回。

内存补丁、cave、浮层全部消失，不涉及 flash 修复。

### 熔断锁死之后怎么解锁

```sh
rm -f /setting/zvc/ko_blocked.flag     # 滤镜链
rm -f /setting/zvc/ui_blocked.flag     # 浮层补丁
rm -f /setting/zvc/ko_fail.n /setting/zvc/ui_fail.n
```

删完重启，脚本会重新尝试。如果又连续 3 次失败，说明这版补丁和当前环境确实不匹配，**不要硬试**，回到第 3 层先停用。

### 最坏情况

相机完全起不来时，先试 USB 服务模式还能不能连上（**这一点本项目未实测**）。能连上就执行第 4 层；连不上只能送修——这也是为什么刷写前必须先做整盘备份。

---

## 十一、给 AI Agent 的复现提示词

把下面整段交给一个有 shell/文件工具、能操作 USB 设备的 Agent，并把本包与相机一起提供：

```
任务：在索尼 α7C 一代、固件 2.03（版本串必须为 39119_08.2026013101）上，部署机内 LOOK 浮层与强度滑条。
已有材料：本 kit（ui_self24.so / payload_ui14.bin / hook4.bin / zvc_fl4_203.ko / zvc_all_sel1.elf / lookctl / look.conf / autoexec_deploy_a7c.sh）。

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
D. 部署浮层：上传 ui_self24.so 为 /setting/zvc/ui_self20.so；复制到 /tmp_bt/a7c-look-ui12.so；写 payload 到 cave 123005396；写 hook 到 seek 27743559；逐项回读。
E. 让用户执行：半按快门 → 轻触屏幕 → 长按 MENU 2 秒；读 /tmp/u.log 与 /setting/zvc/att.log 判断 attach 进度。
F. 验证换档与强度：用户点不同档位、拖强度条，确认画面变化；读 a7c_look_dbg_v1[4] 应为 0。
G. 开机自启：把 autoexec_deploy_a7c.sh 放到 /tmp/autoexec.sh；确认 /etc/ld.so.preload 指向 /tmp/a7c-autoexec.so；重启后读 /setting/zvc/deploy-history.log，应出现 ko_ok / ui_ok / deploy_done，且没有任何 *.flag 残留。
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
- 载荷字符串偏移错位会表现为"状态字变了但没日志、界面不出"
- zig/lld 的 PLT 在这台 glibc 2.11 上不重定位，带外部符号的库必崩
- `.bss` 用静态大池会崩在 `look_menu_init`，改用 mmap 分配器后 `.bss` 只剩 0x770
- Cortex-A5 无 NEON，必须 `-mcpu=cortex_a5-neon`
- 触摸按钮原来按整行 y 判定，滑条附近会误触"离开"；改成 x/y 双限定并向内缩 20px 以上
- `busybox reboot` 被命令过滤器拒绝，重启只能手动关机/拔电池
- **这台机器的"关机"不是断电，是挂起到内存 + 暖启动镜像**（内核参数 `warm.mode=2`、`/sys/power/state` = `mem warm`）。所以 `boot_id` 跨开关机不变、uptime 与 PID 空间重置；判断"是不是同一次开机"不能靠 `boot_id`
- **关机后触摸屏幕会把它唤醒**（唤醒源仍带电，触摸走索尼 IPC 不经过 Linux input，没有 sysfs 开关可拨）。关机后别压到屏幕

---

## 十三、鸣谢

这套东西没有一条路是自己从零走出来的，绝大部分难度都被上游的项目先啃掉了。按贡献排在下面，署名与许可条款见 `NOTICE` 与 `LICENSES/`。

| 项目 | 本方案用到了什么 |
|---|---|
| [harrisonzhenghanyu-web/a7c-look-picker](https://github.com/harrisonzhenghanyu-web/a7c-look-picker) | 浮层交互形态、档位列表与侧栏布局的源头；`luts/` 与机身 18 档里的富士五档数据来自该项目 |
| [waisiwei17/sony-a7c-open-plugin](https://github.com/waisiwei17/sony-a7c-open-plugin) | α7C 专属 18 档重调的思路与实测对比；`luts/` 里 11 档重调包的数据来源 |
| [edwardvon/a7c_custom_lut](https://github.com/edwardvon/a7c_custom_lut) | 2.03 移植调研的主要参照：四站点表、参数打包 ABI（`contrast+9 / sat<<5 / hl<<10 / sh<<15 / fade<<20 / strength<<24`）、`ZVLOOK01` 容器、10-bit gamma96 与 405 节点网格约定，以及"原生创意风格页追加行"的路线。**本项目未采用其 `ld.so.preload` 开机链**，仅借鉴格式与偏移表 |
| [dino2048/ZV-E10-Custom-LUT](https://github.com/dino2048/ZV-E10-Custom-LUT) | 四段色彩拟合与容器格式的蓝本，上面几个 A7C 项目的共同上游 |
| [dino2048/zv-e10-toolkit](https://github.com/dino2048/zv-e10-toolkit) | 相机 shell 通道（root 与命令执行）的实现 |
| [751K/sony-look-bridge](https://github.com/751K/sony-look-bridge) | Sony Creative Look 的目标 cube 与成像管线步骤，用于色彩对标 |
| [ma1co/Sony-PMCA-RE](https://github.com/ma1co/Sony-PMCA-RE) | 索尼固件解包与 USB 服务模式协议研究，2.03 固件分析的起点 |
| [nolan2628/ZVE10-Plugin](https://github.com/nolan2628/ZVE10-Plugin) | 机内插件加载与 UI 注入的早期参考 |
| [abpy/FujifilmCameraProfiles](https://github.com/abpy/FujifilmCameraProfiles) | 富士胶片模拟的目标色彩参考 |
| zig / LLD | 交叉编译工具链，`-mcpu=cortex_a5 -marm` 这一套是本项目浮层库的构建基础 |

本项目新增的部分：2.03 的钩子定位与自包含库、强度滑条、侧滑 + 长按双通道呼出、四道闸与熔断机制、以及上表中的 2.03 站点核对与移植调研。

如果上面某处署名遗漏了你的工作，请开 issue，我补上。