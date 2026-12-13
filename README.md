# PuffPuff

**一只住在 macOS 屏幕边缘的 3D 河豚。** 它会自在地游一小段，停下来摆摆鳍。等它侧过身，点一下鱼鳍，和它击个掌。

[![PuffPuff 演示：贴边巡游、摸额头、揉肚皮和待机舞步](docs/media/PuffPuff-Poster.png)](docs/media/PuffPuff-Guide.mp4)

[▶ 观看 30 秒演示（MP4）](docs/media/PuffPuff-Guide.mp4) · [快速开始](#快速开始) · [鼠标互动](#鼠标互动)

## 快速开始

打开 `PuffPuff.app`，从菜单栏的「设置…」调整河豚大小。需要点击它身后的窗口时，打开点击穿透开关即可。

从源码启动普通版（Public），需要 **macOS 15 或更高版本**，并安装支持 **Swift 6.2** 的 Xcode。在项目根目录运行：

```sh
./scripts/build-app.sh public .build/local
open .build/local/PuffPuff.app
```

## 鼠标互动

| 怎么玩 | 河豚的反应 |
| --- | --- |
| 点一下眼睛 | 眨眼，再跟着指针看一会儿。快速连点三次，它会偏头躲开。 |
| 点一下朝向你的鱼鳍 | 抬鳍和你击掌。 |
| 按住肚皮轻轻来回拖 | 肚皮跟着指针凹下去，松手后弹回来。 |
| 把指针移到鼻尖，停一拍，移开再靠近 | 它会向前一扑。 |
| 双击任意可见部位，第二下按住拖动 | 把河豚搬到桌面的另一处。 |

## 触控板互动

普通版不监听后台触点，但可以在「设置 → 交互 → 互动图鉴」里观看手势演示。想亲手摸头攒爱心、揉出三道水纹，或逗它翻肚大笑，需要触控板版（Raw）和兼容的触控板。

<p align="center">
  <img src="docs/media/PuffPuff-Head.png" width="32%" alt="摸摸额头，爱心填满时河豚眯起眼睛">
  <img src="docs/media/PuffPuff-Belly.png" width="32%" alt="轻揉肚皮，侧下方出现三道水纹">
  <img src="docs/media/PuffPuff-Swim.png" width="32%" alt="河豚侧过身，朝左游动">
</p>

<details>
<summary>启动触控板版</summary>

先退出普通版。触控板版通过 [OpenMultitouchSupport](Probe/Package.swift) 使用 macOS 私有接口，首次构建需下载依赖。

```sh
./scripts/build-app.sh raw .build/local
open .build/local/PuffPuffRawProbe.app
```

开启「后台抚摸」后，把指针放在额头或肚皮上，抬指再落下，用一根手指轻轻来回揉，不要按下触控板。

</details>

## 许可

PuffPuff 自主开发的代码采用 [GNU GPL 第 3 版](LICENSE)（`GPL-3.0-only`），不含后续版本。

代码许可不授予河豚模型、贴图、图标或演示图片与视频的再分发权。使用这些素材前，请另行确认相应授权。第三方依赖遵循各自的许可证。

## 致谢

感谢 [LINUX DO](https://linux.do/) 社区的支持。
