# Contributing to AMCrossfade

欢迎提交 Issue 和 Pull Request！

## 开发与测试

1. 克隆仓库后，运行 `./setup.sh` 检查本地 Theos、`iPhoneOS16.5.sdk` 与 `Preferences.tbd` 环境。
2. 修改核心引擎代码（`Shared/AMCFCrossfadeEngine.m` 等）后，请运行本地单元测试：

```sh
clang -fobjc-arc -Wall -Wextra -Werror \
  -framework Foundation -framework CoreMedia \
  Shared/AMCFCrossfadeEngine.m Shared/AMCFConstants.m tests/AMCFCrossfadeEngineTests.m \
  -o /tmp/amcrossfade-engine-tests && /tmp/amcrossfade-engine-tests
```

3. 提交 PR 前请确认 `make clean package` 可以正常产出 `roothide` 格式 `.deb`，且不包含任何个人设备日志或密钥文件。

## 开源协议

本项目采用 **GPL-3.0** 协议开源。任何基于本项目的修改或衍生分发均须保持相同协议并公开源码。
