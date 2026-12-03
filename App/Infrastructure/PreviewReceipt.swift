#if DEBUG
import UIKit

enum PreviewReceipt {
    static func data() -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 2200))
        return renderer.pngData { context in
            UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 1200, height: 2200))
            func line(_ text: String, x: CGFloat = 90, y: CGFloat, size: CGFloat = 45) {
                (text as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: UIFont.systemFont(ofSize: size), .foregroundColor: UIColor.black])
            }
            line("账单详情", x: 480, y: 130, size: 48)
            line("美团", x: 530, y: 350, size: 60)
            line("-9.91", x: 440, y: 510, size: 110)
            line("交易成功", x: 460, y: 700, size: 50)
            line("订单金额", y: 940); line("9.92", x: 470, y: 940)
            line("福利金抵扣", y: 1050); line("-0.01", x: 470, y: 1050)
            line("支付时间", y: 1200); line("2026-12-03 10:40:40", x: 400, y: 1200, size: 40)
            line("付款方式", y: 1320); line("网商银行储蓄卡(0000)", x: 400, y: 1320, size: 40)
            line("商品说明", y: 1460); line("某食尚餐厅（示例店）", x: 400, y: 1460, size: 40)
            line("收款方全称", y: 1650); line("某平台公司", x: 470, y: 1650)
        }
    }
}
#endif
