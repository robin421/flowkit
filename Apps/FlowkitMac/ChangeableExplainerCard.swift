import FlowCore
import SwiftUI

/// A beginner-facing card that honestly separates "changes the proxy decides locally" (these take
/// effect immediately) from "values the server computes" (changing the response only edits what the
/// phone displays; the next request is still checked and rejected server-side). It keeps users'
/// expectations realistic and steers requests away from paywall/quota bypass — which the tool
/// cannot achieve and which also trips an AI assistant's safety filters.
///
/// Shown both on the AI assistant page and on the 改包规则 page so it reaches users of every build.
struct ChangeableExplainerCard: View {
    @State private var expanded = false

    var body: some View {
        InsetGroupedCard(padding: 16) {
            DisclosureGroup(isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("本地说了算 · 改了立刻有效")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(FlowColors.green)
                        changeRow(ok: true, title: "改请求 / 响应头", desc: "CORS、Cache-Control、自定义调试头——由你这台代理决定，立刻生效。")
                        changeRow(ok: true, title: "拦广告 / 分流", desc: "广告、埋点域名直接 reject；其余域名归类代理或直连。")
                        changeRow(ok: true, title: "本地 Mock / 改状态码", desc: "把某个接口替换成你准备的返回，用来联调和测试异常。")
                        changeRow(ok: true, title: "自动签到脚本", desc: "用你自己的登录态定时重放签到请求（凭证存 $prefs，不硬编码）。")
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("服务器算的 · 本地改了只是改显示")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(FlowColors.red)
                        changeRow(ok: false, title: "额度 / 次数 / 余额", desc: "计数在服务器上。把响应里的数字改大，界面会变，但下次请求服务器那边还是旧值，照样被驳回。")
                        changeRow(ok: false, title: "VIP / 会员 / 解锁", desc: "权限由服务器下发并复核，改本地响应解锁不了真正的付费功能。")
                        changeRow(ok: false, title: "带签名的接口", desc: "出现 sign 等签名参数，说明它防伪造、防重放，改包推不出算法时请停下来问清楚，别去逆向。")
                    }
                    Text("一句话：接口返回的数据，凡是“服务器会再核对一遍”的，本地改了都只是改你手机上的显示。这类不光工具做不到，交给 AI 也会被判成绕过付费而拒绝。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(FlowColors.inkSecondary)
                        .padding(.top, 2)
                }
                .padding(.top, 10)
            } label: {
                HStack(spacing: 10) {
                    AppIconSquare(symbol: "lightbulb.max.fill", color: FlowColors.orange, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("改包能改什么？为什么有的改了有效、有的没用")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(FlowColors.inkPrimary)
                        Text("先搞懂边界，少走弯路（点开看）")
                            .font(.system(size: 11.5))
                            .foregroundStyle(FlowColors.inkSecondary)
                    }
                }
            }
            .tint(FlowColors.inkSecondary)
        }
    }

    private func changeRow(ok: Bool, title: String, desc: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(ok ? FlowColors.green : FlowColors.red)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(FlowColors.inkPrimary)
                Text(desc)
                    .font(.system(size: 11.5))
                    .foregroundStyle(FlowColors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}
