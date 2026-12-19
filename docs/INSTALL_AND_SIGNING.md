# 安装与签名配置

本文说明如何在这台 Mac 上安装 FluidVoiceMod（开发版），以及如何让重新构建后不再丢失系统权限。

## 安装

```bash
./install.sh            # 构建并安装到 ~/Applications
./install.sh --skip-build   # 只安装已构建好的应用
```

安装器把应用复制到 `~/Applications/FluidVoiceMod Debug.app`，不需要管理员权限。设置保存在 `~/Library`，重装不会丢。

安装完成后打开应用，按提示完成「Finish setup」：

1. **Microphone → Set up**：在系统对话框里点「許可」，麦克风授权完成。
2. **Typing access → Set up**：打开系统设置的辅助功能页，允许 FluidVoiceMod Debug。

如果系统设置里找不到应用，先执行 `tccutil reset Accessibility com.FluidApp.fork.debug` 和 `tccutil reset Microphone com.FluidApp.fork.debug`，再重启应用让它重新弹出授权请求。

## 签名与权限稳定

macOS 的权限（辅助功能、麦克风）按「bundle id + 代码签名身份」记录。开发版如果没有稳定的签名身份，每次重新构建签名都会变化，系统就把旧授权作废——这就是之前每次重装都要重新授权的原因。

本仓库的构建脚本已支持两种签名方式，自动选择：

1. **Apple Development 证书**（优先）：Xcode 账户里创建的证书。有效期内用它签名，同一张证书下的权限跨重建保留。
2. **固定自签证书**（回退）：没有有效 Apple Development 证书时，构建脚本自动使用登录钥匙串里名为 `FluidVoiceMod Debug` 的自签代码签名证书。签名身份固定，权限不再丢。

### 在新 Mac 上配置固定自签证书

如果新 Mac 上没有 Apple Development 证书，生成一次即可（有效期 10 年）：

```bash
openssl req -new -x509 -days 3650 -nodes -newkey rsa:2048 \
  -keyout /tmp/fv.key -out /tmp/fv.crt \
  -subj "/CN=FluidVoiceMod Debug" \
  -addext "extendedKeyUsage=codeSigning" 2>/dev/null
openssl pkcs12 -export -out /tmp/fv.p12 \
  -inkey /tmp/fv.key -in /tmp/fv.crt -name "FluidVoiceMod Debug" -passout pass:fluid
security import /tmp/fv.p12 -k ~/Library/Keychains/login.keychain-db \
  -P fluid -T /usr/bin/codesign
security add-trusted-cert -p codeSign -k ~/Library/Keychains/login.keychain-db /tmp/fv.crt
rm /tmp/fv.key /tmp/fv.crt /tmp/fv.p12
```

完成后 `security find-identity -v -p codesigning` 应显示 `FluidVoiceMod Debug` 为有效身份。之后 `./install.sh` 会自动使用它，无需其他配置。

证书和私钥保存在本机钥匙串里，不随仓库走。每台 Mac 各自生成一份即可；权限记录本来也只在本机有效，不需要各台机器用同一张证书。名字可用环境变量 `FLUIDVOICE_STABLE_SIGNING_IDENTITY` 改（默认 `FluidVoiceMod Debug`）。

### 已有 Apple Development 证书时

不需要做任何事：构建脚本优先用它签名。证书过期后自动回退到固定自签证书，权限不再中断。

## 验证权限是否稳定

重新构建安装后，打开系统设置 → 隐私与安全性，检查：

- **辅助功能**：FluidVoiceMod Debug 的开关还在、开着。
- **麦克风**：FluidVoiceMod Debug 在列表里、开着。

两个都保留，说明固定签名生效。也可以在日志 `~/Library/Logs/Fluid/Fluid.log` 里确认 `Event tap successfully created and enabled`。