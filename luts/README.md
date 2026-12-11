# 滤镜包可选版本（18 档，FW 2.03）

`zvc_all_sel1.elf` 只有 40,960 B，里面是 18 套 LOOK 的颜色参数；**档名不在这个文件里**，在浮层库里。所以换包不换库，效果是"颜色变了、名字不变"。

仓库默认带的是第 1 版（放在 `bin/`），这里另外提供三版，自己挑。

## 四版对照

| # | 文件 | 大小 | SHA-256 | 里面是什么 | 与第 1 版的差别 |
|---|---|---|---|---|---|
| 1 | `bin/zvc_all_sel1.elf`（默认） | 40,960 | `62227d8c454ca498ed6d2541826bc7cb0a061ff1417138d6a017808c1061c745` | 上游 [a7c-look-picker](https://github.com/harrisonzhenghanyu-web/a7c-look-picker) 的 v3 中文包（`looks-v3-cn.bin`）转成 2.03 槽位包，18 档全换 | — |
| 2 | `luts/2-waisiwei17-11档.elf` | 40,960 | `d158cb4fd71d0d3874a0345f031cbac260bb0c3077dc563011cb5b08b3967043` | 在第 1 版上，把 11 个同名档换成 [waisiwei17](https://github.com/waisiwei17/sony-a7c-open-plugin) 在 α7C 上闭环重调的数据 | 槽 0、1、2、3、4、5、6、7、9、11、12 |
| 3 | `luts/3-waisiwei17-11档-哈苏.elf` | 40,960 | `3c5f731a5aa840cfce448c6d0216c3262be59455cdff6b3cdcf52b969e8186de` | 第 2 版 + 槽 13 换成自己拟合的哈苏 | 槽 0–7、9、11、12、13 |
| 4 | `luts/0-改造前机身原件.elf` | 40,960 | `44cf951401996c313be43f75b3a5bf2eab92df3d52857ad8b0bcbfe3bb09ca74` | 改造前从机身取下来的原件：原厂参数表 | 18 个槽全不同，前 4 KB 包头与第 1 版逐字节相同 |

**第 4 版不是"原厂 18 档"。** 索尼没有 18 档：机身菜单里的 Creative Look 只有 10 个可选档，而这个文件是那张 18 槽位（18 × 2,048 B）的参数表，槽位格式固定 18 个，不代表有 18 个原厂档位可选。它的身份是"改造前机身里那张表"，用于对照和彻底回退，跟"18 档滤镜"不是一回事。

这版的身份可以互相印证：它和 12-04 那次机身备份只差槽 14、15（当时被换成哈苏/徕卡的两档），其余 16 槽逐字节相同；同时它与上游 `a7c-look-picker` v2 线自带的 `vendor/zvc_all_sel1.elf` 逐字节一致（v2 只改界面、不动滤镜，直接用机身原表）。

槽 8（富士 RA）、10（富士 ACROS）、14（人像 400）、15（金 200）、16（柯达 2383）、17（电影 800T）在 1–3 三版里都是上游 v3 数据，没动。

## 怎么选

- **求稳、要作者长期实拍过的那一版**：第 1 版。它从 12-06 起在机上跑了多日，也是相机里 `zvc_all_sel1.bak_20261210` 备份的内容。
- **想要 waisiwei 重调的 FL / 富士 / GR 味道**：第 3 版。档名与仓库浮层库对得上，是相机当前在用的那一版（`zvc_all_sel1.ww11_hassel`）。
- **只想对比机身原来的样子**：第 4 版，改造前原件（相当于关掉 18 档、回到动刀之前）。
- **第 2 版是第 3 版的前身**（槽 13 还是徕卡 M9），留作历史对照。注意它的槽 13 参数是徕卡 M9，而仓库浮层库在该槽显示「哈苏」，用这版时第 14 行名实不符——要留着这版，自己接受这点或用第 3 版。

## 刷入

```sh
# 1. 先备份现行包
cp -f /setting/zvc/zvc_all_sel1.elf /setting/zvc/zvc_all_sel1.bak_$(date +%Y%m%d)

# 2. 上传为临时名，回读核对 40,960 B 与 SHA-256 后再改名
mv -f /setting/zvc/<上传的临时文件> /setting/zvc/zvc_all_sel1.elf

# 3. 权限必须可执行
chmod 755 /setting/zvc/zvc_all_sel1.elf
```

冷启动一次才生效。上传工具常把权限改成 644，那会让颜色全掉（部署脚本会 `chmod 755` 并记一行 `exec_fix`，12 月 5 日那次"颜色全掉"就是这么来的）。

## 回退

```sh
cp -f /setting/zvc/zvc_all_sel1.bak_20261210 /setting/zvc/zvc_all_sel1.elf
chmod 755 /setting/zvc/zvc_all_sel1.elf
```

冷启动。滤镜包不在开机链路上（`ld.so.preload → 启动器 → 部署脚本` 不读它的内容），包坏了的表现是"滤镜不生效/界面重启"，不会让相机开不了机。

## 兼容性

- 只对 **FW 2.03** 有效；包大小必须正好 40,960 B。
- 换包时浮层库不用动，档名也不会变。想改档名要改库（见 `docs/18档对照.md`）。
- 第 2、3 版的 11 档数据是在 **FW 2.00** 真机上调的，模块与参数格式相同，但两版成像前段是否完全一致，离线证明不了，建议同一场景、同一白平衡自己各拍一张对比。

## 来源与许可

这些是**修改版**，不是上游发布的原文件，在这里标明改动：

- 第 1–3 版都建立在 [harrisonzhenghanyu-web/a7c-look-picker](https://github.com/harrisonzhenghanyu-web/a7c-look-picker) 的 18 档 v3 中文包上（PolyForm Noncommercial 1.0.0）。
- 第 2、3 版的 11 档参数来自 [waisiwei17/sony-a7c-open-plugin](https://github.com/waisiwei17/sony-a7c-open-plugin) v0.3.1 的 α7C 重调数据（PolyForm Noncommercial 1.0.0），只做纯数据搬运，未使用他的任何程序文件。
- 第 3 版槽 13 的哈苏为本项目自行拟合，非上游数据。
- 第 4 版是索尼固件衍生物，版权归索尼，仅为可复现而附带。

以上均**仅限非商业用途**，条款见仓库根目录 `NOTICE` 与 `LICENSES/`。
