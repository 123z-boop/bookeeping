#if DEBUG
import UIKit
import AppIntents
import UniformTypeIdentifiers
import BookkeepingCore

enum PreviewReceipt {
    @MainActor static func seedMonthOverview(model: AppModel) async {
        model.month = BookCalendar.date("2026-12-15 12:00:00")!
        _ = await model.perform { repository in
            let ledger = try await repository.defaultLedgerID()
            let items: [(String, String, String, Int64)] = [
                ("12-08 18:00", "小巷晚餐", "dinner", 2300),
                ("12-08 12:00", "食堂套餐", "lunch", 1290),
                ("12-08 08:00", "豆浆油条", "breakfast", 650),
                ("12-07 19:00", "电影票", "fun", 3600),
                ("12-07 15:00", "拿铁", "snacks", 1500),
                ("12-07 09:00", "地铁", "transport", 400),
                ("12-06 17:00", "桶装水", "daily", 2000),
                ("12-06 12:00", "牛肉面", "lunch", 1600),
                ("12-01 08:00", "月初早餐", "breakfast", 800),
                ("11-30 20:00", "上月购物", "daily", 3000)
            ]
            for (index, item) in items.enumerated() {
                let date = BookCalendar.date("2026-" + item.0 + ":00")!
                try await repository.saveEntry(Entry(id: "monthly-\(index)", ledgerID: ledger, amount: item.3,
                                                     paidAt: date, title: item.1, categoryID: item.2, createdAt: date))
            }
        }
    }
    @MainActor static func seedDayGroups(model: AppModel) async {
        if await model.perform({ repository in
            let ledger = try await repository.defaultLedgerID(), now = Date()
            for (id, title, date, amount, created) in [
                ("day-dinner", "Day dinner", "2026-12-06 18:00:00", Int64(1800), -1.0),
                ("day-lunch", "Day lunch", "2026-12-06 12:00:00", Int64(1200), -2.0),
                ("day-water", "Day water", "2026-12-05 10:00:00", Int64(2000), -3.0),
                ("day-historical", "Day historical", "2026-10-26 10:00:00", Int64(500), 0.0)
            ] { try await repository.saveEntry(Entry(id: id, ledgerID: ledger, amount: amount, paidAt: BookCalendar.date(date)!, title: title, createdAt: now.addingTimeInterval(created))) }
        }) { model.overviewPath = [.entries] }
    }
    @MainActor static func seedDraftRetention(model: AppModel) async {
        guard model.drafts.isEmpty && model.entries.isEmpty else { return }
        do {
            let repository = try Persistence.repository(), ledger = try await repository.defaultLedgerID(), now = Date()
            for (title, age) in [("Expired draft", 4.0), ("Recent draft", 2.0), ("Fresh draft", 0.0)] {
                let filename = try AppStoragePaths.writeImage(data(), id: UUID().uuidString)
                try await repository.saveDraft(Draft(entry: Entry(ledgerID: ledger, amount: 100, title: title), imageFilename: filename, createdAt: now.addingTimeInterval(-age * 86_400)))
            }
            try await repository.saveEntry(Entry(ledgerID: ledger, amount: 1200, title: "Confirmed entry"))
            await model.refresh()
            let referenced = Set(model.drafts.compactMap(\.imageFilename))
            let remaining = try FileManager.default.contentsOfDirectory(atPath: AppStoragePaths.images.path)
            guard remaining.count == 2 && Set(remaining) == referenced else { model.error = "到期草稿截图清理失败。"; return }
            model.overviewPath = [.drafts]
        } catch { model.error = error.localizedDescription }
    }
    @MainActor static func checkDefaultWidget(model: AppModel) async {
        let ledger = Ledger(name: "Widget switch test", monthlyBudget: 990000)
        guard await model.perform({ repository in
            try await repository.saveLedger(ledger)
            try await repository.saveEntry(Entry(ledgerID: ledger.id, amount: 1200, title: "Widget synthetic expense"))
        }) else { return }
        guard await model.perform({ try await $0.setDefaultLedger(ledger.id) }) else { return }
        do {
            let value = try JSONDecoder().decode(WidgetSnapshot.self, from: Data(contentsOf: AppStoragePaths.widget))
            guard value.ledgerID == ledger.id && value.spent == 1200 && value.remaining == 988800 else {
                model.error = "默认账本或预算未同步到小组件数据。"; return
            }
            model.selectedLedgerID = ledger.id
            model.overviewPath = [.entries]
        } catch { model.error = error.localizedDescription }
    }
    @MainActor static func seedStress(model: AppModel) async {
        if await model.perform({ repository in
            let ledger = try await repository.defaultLedgerID(), now = Date()
            for index in 0..<1500 {
                try await repository.saveEntry(Entry(ledgerID: ledger, amount: Int64(index + 100), paidAt: now.addingTimeInterval(-Double(index) * 60), title: "Stress \(index)", categoryID: index % 2 == 0 ? "daily" : "lunch"))
            }
        }) { model.overviewPath = [.entries] }
    }
    @MainActor static func openHistoric(model: AppModel) async {
        do {
            let repository = try Persistence.repository()
            let id = UUID().uuidString
            let entry = Entry(ledgerID: try await repository.defaultLedgerID(), amount: 2000, paidAt: BookCalendar.date("2026-10-26 17:13:05")!, title: "Historic water", merchant: "Synthetic store", transactionID: "TEST-HISTORIC", sourceDraftID: id)
            let draft = Draft(id: id, entry: entry)
            try await repository.saveDraft(draft); model.editor = .init(draft: draft)
        } catch { model.error = error.localizedDescription }
    }
    @MainActor static func missingImage(model: AppModel) async {
        do { _ = try await PreparePaymentDraftIntent().perform(); model.error = "错误：缺少截图时仍然成功。" }
        catch { model.error = error.localizedDescription }
    }
    @MainActor static func openThroughIntent(model: AppModel) async {
        do {
            let intent = PreparePaymentDraftIntent()
            intent.image = IntentFile(data: data(), filename: "synthetic-receipt.png", type: .png)
            _ = try await intent.perform()
            await model.consumePendingDraft()
        } catch { model.error = error.localizedDescription }
    }
    static func englishReceiptData() -> Data {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 2200), format: format)
        return renderer.pngData { context in
            UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 1200, height: 2200))
            func line(_ text: String, x: CGFloat = 70, y: CGFloat, size: CGFloat = 40) {
                (text as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: UIFont.systemFont(ofSize: size), .foregroundColor: UIColor.black])
            }
            line("Transaction Details", x: 330, y: 110, size: 48)
            line("View all", x: 1000, y: 120, size: 34)
            line("美团", x: 530, y: 330, size: 60)
            line("Translate", y: 435)
            line("-9.93", x: 440, y: 510, size: 110)
            line("Transaction successful", x: 345, y: 700, size: 45)
            line("Payment time", y: 870); line("2026-12-08 11:30:26", x: 430, y: 870)
            line("Payment", y: 1000); line("MYbank Debit Card(0000)", x: 430, y: 1000)
            line("method", y: 1060)
            line("Item description", y: 1190)
            line("某食尚餐厅（示例店） –美团App–", x: 430, y: 1190, size: 35)
            line("261208111003000013000000000000", x: 430, y: 1250, size: 35)
            line("94", x: 430, y: 1310, size: 35)
            line("Bonus", y: 1460); line("立即领取10积分", x: 430, y: 1460)
            line("Full name of", y: 1610); line("某平台公司", x: 430, y: 1610)
            line("payee", y: 1670)
            line("More", x: 550, y: 1810)
            line("Bill Management", y: 1950)
            line("Transactions Category", y: 2070); line("Leisure", x: 900, y: 2070)
        }
    }
    static func englishPaymentSummaryData() -> Data {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 1280, height: 2774), format: format)
        return renderer.pngData { context in
            let colors = [UIColor(red: 0.09, green: 0.45, blue: 0.98, alpha: 1).cgColor, UIColor.white.cgColor] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
            context.cgContext.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 800), end: CGPoint(x: 0, y: 2774), options: [.drawsBeforeStartLocation])
            func line(_ text: String, x: CGFloat = 70, y: CGFloat, size: CGFloat = 43, color: UIColor = .white, weight: UIFont.Weight = .medium) {
                (text as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
            }
            line("16:32", y: 55, size: 47)
            line("Payment Successful", x: 450, y: 210, size: 50, weight: .regular)
            line("Done", x: 1120, y: 190)
            line("¥", x: 465, y: 375, size: 90, weight: .regular)
            line("9.31", x: 540, y: 330, size: 140)
            line("美团", y: 560); line("¥ 9.33", x: 1070, y: 560)
            line("Coupon", y: 637); line("- ¥ 0.02", x: 1045, y: 637)
            line("Payment method", y: 712); line("MYbank Debit Card(0000)", x: 675, y: 712, size: 40)
            UIColor.white.setFill(); UIBezierPath(roundedRect: CGRect(x: 40, y: 795, width: 1200, height: 235), cornerRadius: 50).fill()
            line("+10", x: 325, y: 845, size: 65, color: .systemOrange)
            line("支付宝积分", x: 475, y: 860, size: 46, color: .black)
            line("可兑换超值权益", x: 325, y: 935, size: 38, color: .gray)
            UIColor.white.setFill(); UIBezierPath(roundedRect: CGRect(x: 25, y: 1495, width: 210, height: 210), cornerRadius: 40).fill()
            line("Translate", x: 55, y: 1625, size: 35, color: .systemBlue, weight: .regular)
            line("Done", x: 560, y: 2560, size: 53, color: .systemBlue, weight: .regular)
        }
    }
    static func paymentSummaryData() -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 2200))
        return renderer.pngData { context in
            UIColor(red: 0.1, green: 0.45, blue: 0.98, alpha: 1).setFill(); context.fill(CGRect(x: 0, y: 0, width: 1200, height: 2200))
            func line(_ text: String, x: CGFloat = 70, y: CGFloat, size: CGFloat = 45, color: UIColor = .white) {
                (text as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: UIFont.systemFont(ofSize: size), .foregroundColor: color])
            }
            line("11:30 配送中 11:43送达", y: 45, size: 32)
            line("支付成功", x: 430, y: 210, size: 60)
            line("¥12.88", x: 330, y: 360, size: 130)
            line("示例平台商户", y: 620); line("¥12.90", x: 930, y: 620)
            line("网商银行福利金抵扣", y: 730); line("-¥0.02", x: 930, y: 730)
            line("付款方式", y: 840); line("网商银行储蓄卡(0000)", x: 640, y: 840)
            UIColor.white.setFill(); context.fill(CGRect(x: 40, y: 1020, width: 1120, height: 1000))
            line("支付有礼", y: 1060, color: .black)
            line("1.47", x: 160, y: 1260, size: 200, color: .red)
            line("到店支付立减红包", y: 1560, color: .black)
            line("+10 支付宝积分", y: 1790, color: .black)
        }
    }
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
