# SketchUp 的 Rhino 风格触控板导航

适用于 Apple Silicon Mac 上的 SketchUp 2024。从 [GitHub Releases](https://github.com/cautious233/SketchUp-Rhino-Trackpad/releases/latest) 下载 RBZ，在 SketchUp 的「扩展程序 → 扩展程序管理器 → 安装扩展程序」中选择它，重启后默认启用。使用「扩展程序 → Rhino 触控板导航」临时关闭或重新启用，设置会在下次启动时恢复。

| 在建模画布上的操作 | 效果 |
| --- | --- |
| 双指滑动 | 环绕手势开始时光标所指的位置 |
| Shift + 双指滑动 | 平移 |
| 捏合或张开 | 以光标位置为中心缩放 |
| 在标准顶、底、前、后、左、右视图双指滑动 | 从当前视角环绕模型，保持原投影方式 |
| 使用鼠标滚轮或中键 | 由 SketchUp 原生导航处理 |

轻扫松手后，相机会按手速减速。快速捏合或张开后松手，视图会沿原方向再缩放一点，额外倍率变化小于 3%，最长约 0.22 秒。先停稳再松手，视图会停在当前倍率。再次触碰触控板即可停止惯性。保持两指接触时，同向移动控制环绕，张开或合拢控制缩放；轻微的指距变化会被过滤。

光标指向空白时，以模型中心所在的深度作为导航参考。导航期间可以继续使用当前建模工具。插件只在 SketchUp 进程内的建模画布上处理手势。

本机验证环境为 SketchUp 24.0.554 的 Metal 建模视口。原生组件和 Ruby 源码位于 src 和 plugin，运行 ./build.sh 可在具备 Xcode 命令行工具的 Apple Silicon Mac 上重新打包。

## 构建和测试

在项目根目录运行以下命令，可执行惯性和手势切换测试并生成 RBZ 安装包。

```sh
c++ -std=c++14 tests/motion.cpp -o /tmp/sketchup-trackpad-motion-test
/tmp/sketchup-trackpad-motion-test
./build.sh
```
