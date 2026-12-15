# FLUX for iPhone

在 Xcode 打开 `FLUX.xcodeproj`，选择 `FLUX` scheme 和 iOS 26 或更新版本的 iPhone。登录页填写 Go 面板的 HTTPS 地址，应用会使用该面板的现有账户及权限。模拟器也接受本机的 HTTP 回环地址，例如 `http://127.0.0.1:6365`。

## 签名与通行证密钥

真机 build 使用自己的 Apple 开发团队与配置描述文件。用 iPhone 创建和使用通行证密钥时，App 签名和面板域名需配置为同一关联域。密码登录，以及已经登记的密钥列表和移除操作使用面板的现有接口。

在 Xcode 的 Build Settings 或签名构建命令中设置以下两个值。

| 设置 | 值 |
| --- | --- |
| `FLUX_PASSKEY_DOMAIN` | 面板的 HTTPS 主机名，如 `panel.example.com` |
| `FLUX_ENTITLEMENTS_FILE` | `FLUXPasskeys.entitlements` |

在面板设置 `FLVX_WEBAUTHN_ORIGIN=https://panel.example.com`，并在该 HTTPS 域名的 `/.well-known/apple-app-site-association` 提供 `webcredentials`。以下应用标识中的团队 ID 与 Bundle ID 需匹配 App 签名。

```json
{
  "webcredentials": {
    "apps": ["TEAMID.app.flux.panel"]
  }
}
```

[Apple 通行证密钥说明](https://developer.apple.com/documentation/authenticationservices/supporting-passkeys/)

## 登录验证码

面板启用 Cloudflare Turnstile 时，iPhone 使用内嵌的安全验证窗口获取验证凭证，Go 面板校验凭证。沿用现有面板的站点密钥、服务器密钥和域名配置。

[Cloudflare 移动端集成说明](https://developers.cloudflare.com/turnstile/get-started/mobile-implementation/)
