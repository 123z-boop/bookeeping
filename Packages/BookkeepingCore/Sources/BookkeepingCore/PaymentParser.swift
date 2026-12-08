import Foundation

public struct RecognizedLine: Codable, Sendable {
    public var text: String
    public var confidence: Float
    public var x: Double
    public var y: Double
    public var height: Double
    public init(text: String, confidence: Float = 1, x: Double = 0, y: Double = 0, height: Double = 0.02) { self.text = text; self.confidence = confidence; self.x = x; self.y = y; self.height = height }
}

public struct PaymentRecognition: Sendable {
    public var amount: Int64?
    public var paidAt: Date
    public var title: String
    public var merchant: String
    public var categoryID: String
    public var channel: String
    public var paymentMethod: String
    public var transactionID: String
    public var note: String
    public var originalText: String
    public var kind: EntryKind
    public var warnings: [String]
}

public enum PaymentParser {
    private static let labels = ["当前状态", "交易状态", "支付时间", "付款时间", "交易时间", "商品说明", "商品名称", "商品", "交易说明", "商户全称", "商家名称", "商户名称", "收款方全称", "收款方", "收款商户", "收单机构", "支付方式", "付款方式", "交易订单号", "交易单号", "商户单号", "订单号", "订单金额", "实付金额", "优惠", "支付奖励", "支付有礼", "支付宝积分", "账单分类", "账单管理", "更多", "计入收支", "标签", "备注"]
    // Normalize UI labels only. Merchant/product values and the original OCR text remain intact.
    private static let englishLabels: [(String, [String])] = [
        ("账单详情", ["Transaction details", "Bill details"]),
        ("当前状态", ["Current status", "Transaction status"]),
        ("支付时间", ["Payment time", "Transaction time", "Time of payment"]),
        ("付款方式", ["Payment method", "Payment mode"]),
        ("商品说明", ["Item description", "Product description", "Product name", "Item name", "Description"]),
        ("商户全称", ["Merchant name", "Merchant full name", "Merchant"]),
        ("收款方全称", ["Full name of payee", "Payee full name", "Payee's full name", "Payee"]),
        ("交易单号", ["Transaction number", "Transaction no.", "Transaction ID"]),
        ("商户单号", ["Merchant order number", "Merchant order no."]),
        ("订单号", ["Order number", "Order no.", "Order ID"]),
        ("订单金额", ["Order amount", "Original amount", "Original price"]),
        ("实付金额", ["Actual payment", "Actual amount paid", "Amount paid", "Payment amount", "Total paid"]),
        ("优惠", ["Discount", "Savings", "Deduction", "Coupon", "Coupons", "Voucher", "Vouchers", "Cashback"]),
        ("支付奖励", ["Payment rewards", "Bonus", "Rewards"]),
        ("支付有礼", ["Payment offers"]),
        ("账单管理", ["Bill management"]),
        ("账单分类", ["Transactions category", "Transaction category"]),
        ("计入收支", ["Included in statistics"]),
        ("标签", ["Labels", "Tags"]), ("备注", ["Notes"]), ("更多", ["More"]),
        ("退款成功", ["Refund successful", "Refund succeeded", "Refunded"]),
        ("交易成功", ["Transaction successful", "Transaction succeeded"]),
        ("支付成功", ["Payment successful", "Payment succeeded", "Paid successfully"]),
        ("支付失败", ["Payment failed", "Transaction failed"]),
        ("待支付", ["Awaiting payment", "Pending payment", "Waiting for payment"]),
        ("支付处理中", ["Payment processing", "Processing payment"]), ("已关闭", ["Transaction closed"])
    ]
    private static let englishPrefixes = englishLabels.flatMap { canonical, names in names.map { ($0, canonical) } }.sorted { $0.0.count > $1.0.count }
    private static func normalizeLabel(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for (name, canonical) in englishPrefixes {
            let pattern = "^" + NSRegularExpression.escapedPattern(for: name).replacingOccurrences(of: " ", with: #"\s+"#) + #"(?=$|[\s:：>›])"#
            if let range = trimmed.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
                return canonical + " " + trimmed[range.upperBound...]
            }
        }
        return trimmed
    }
    private static func isInterfaceControl(_ text: String) -> Bool {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["translate", "translation", "view all", "all bills", "back", "done", "add", "please select.", "please select"].contains(value)
    }
    private static func chineseBrand(_ text: String) -> String {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let aliases = ["meituan": "美团", "meituan app": "美团", "alipay": "支付宝", "wechat": "微信", "wechat pay": "微信支付", "pinduoduo": "拼多多", "taobao": "淘宝", "jd.com": "京东", "ele.me": "饿了么"]
        return aliases[value.lowercased()] ?? value
    }
    private static func normalizedRows(_ grouped: [[RecognizedLine]]) -> [String] {
        var parts = grouped.map { $0.sorted { $0.x < $1.x } }
        // English labels often occupy two lines in the narrow left column. Join only
        // aligned label fragments, so a value in the right column is never consumed.
        let splitLabels = [("Payment", "method"), ("Payment", "time"), ("Item", "description"), ("Full name of", "payee"), ("Transaction", "successful")]
        for row in parts.indices {
            guard row + 1 < parts.count else { continue }
            for column in parts[row].indices {
                let head = parts[row][column].text.trimmingCharacters(in: .whitespacesAndNewlines)
                for split in splitLabels where head.caseInsensitiveCompare(split.0) == .orderedSame {
                    guard let tail = parts[row + 1].firstIndex(where: { abs($0.x - parts[row][column].x) < 0.08 && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(split.1) == .orderedSame }) else { continue }
                    parts[row][column].text = split.0 + " " + split.1
                    parts[row + 1][tail].text = ""
                    break
                }
            }
        }
        return parts.map { row in row.map(\.text).filter { !$0.isEmpty && !isInterfaceControl($0) }.map(normalizeLabel).joined(separator: " ") }
    }
    public static func parse(lines: [RecognizedLine], capturedAt: Date = Date()) -> PaymentRecognition {
        let sorted = lines.sorted { $0.y == $1.y ? $0.x < $1.x : $0.y > $1.y }
        var grouped: [[RecognizedLine]] = []
        for line in sorted {
            if let index = grouped.lastIndex(where: { abs(($0.first?.y ?? 0) - line.y) < max(0.008, min($0.first?.height ?? 0.02, line.height) * 0.55) }) { grouped[index].append(line) }
            else { grouped.append([line]) }
        }
        let full = grouped.map { $0.sorted { $0.x < $1.x }.map(\.text).joined(separator: " ") }.joined(separator: "\n")
        let rows = normalizedRows(grouped)
        let compact = rows.joined().replacingOccurrences(of: " ", with: "")
        func field(_ names: [String], continuation: Bool = false) -> String {
            for (index, row) in rows.enumerated() {
                guard let name = names.first(where: { row.trimmingCharacters(in: .whitespaces).hasPrefix($0) }) else { continue }
                var value = String(row.trimmingCharacters(in: .whitespaces).dropFirst(name.count)).trimmingCharacters(in: CharacterSet(charactersIn: " ：:>›"))
                var cursor = index + 1
                while cursor < rows.count && (value.isEmpty || continuation) {
                    let next = rows[cursor]
                    if next.trimmingCharacters(in: .whitespaces).isEmpty { cursor += 1; continue }
                    if labels.contains(where: { next.trimmingCharacters(in: .whitespaces).hasPrefix($0) }) { break }
                    value += (value.isEmpty ? "" : " ") + next
                    cursor += 1
                    if !continuation { break }
                }
                if !value.isEmpty { return value }
            }
            return ""
        }
        var warnings: [String] = []
        let failed = ["支付失败", "交易失败", "等待付款", "待支付", "已关闭", "付款中", "支付处理中"].contains { compact.contains($0) }
        let succeeded = ["支付成功", "付款成功", "交易成功", "退款成功", "已退款"].contains { compact.contains($0) }
        if failed { warnings.append("页面显示未成功完成的交易，请核对后再保存。") }
        else if !succeeded { warnings.append("未找到明确的付款成功状态，请核对。") }
        let channel: String
        if compact.contains("财付通") || compact.contains("零钱通") || compact.contains("微信") || compact.contains("零钱") || compact.localizedCaseInsensitiveContains("wechat") || compact.localizedCaseInsensitiveContains("weixin") { channel = "微信" }
        else if compact.contains("支付宝") || compact.contains("网商银行") || compact.contains("花呗") || compact.contains("余额宝") || compact.localizedCaseInsensitiveContains("alipay") || compact.localizedCaseInsensitiveContains("mybank") { channel = "支付宝" }
        else if compact.contains("云闪付") { channel = "云闪付" }
        else if compact.contains("ApplePay") || compact.contains("Apple Pay") { channel = "Apple Pay" }
        else { channel = "其他" }
        var scored: [(Int64, Double, Int)] = []
        let amountPattern = #"[-−－–—]?\s*[¥￥]?\s*\d{1,8}\s*[.．]\s*\d\s*\d(?!\d)"#
        let promotionalStart = rows.firstIndex { row in ["支付有礼", "支付奖励", "支付宝积分"].contains { row.contains($0) } } ?? rows.count
        let paymentSummary = succeeded && !compact.contains("账单详情") && !compact.contains("当前状态")
        let successRow = rows.firstIndex { row in ["支付成功", "付款成功", "交易成功", "退款成功", "已退款"].contains { row.contains($0) } }
        // The large standalone total is above the merchant/order/coupon section.
        // If OCR misses that total, a listed order amount must not silently replace it.
        let summaryDetailsStart = successRow.flatMap { success in
            rows.indices.first { index in
                index > success && !rows[index].trimmingCharacters(in: .whitespaces).isEmpty && rows[index].range(of: #"[\p{Han}A-Za-z]"#, options: .regularExpression) != nil
            }
        } ?? rows.count
        func discountRow(_ row: String) -> Bool { ["优惠", "抵扣", "福利", "折扣", "红包", "立减"].contains { row.contains($0) } }
        func explicitPaidRow(_ row: String) -> Bool { ["实付", "实际付款", "实际支付", "付款金额", "支出金额"].contains { row.contains($0) } }
        func withoutTrailingAmount(_ row: String) -> String { row.replacingOccurrences(of: amountPattern + #"\s*元?\s*$"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
        for (index, row) in rows.enumerated() {
            if index >= promotionalStart { continue }
            if row.range(of: #"\d{4}[-年/]\d{1,2}[-月/]"#, options: .regularExpression) != nil || row.contains("单号") { continue }
            for match in matches(amountPattern, row) {
                let clean = match.replacingOccurrences(of: "．", with: ".").replacingOccurrences(of: #"[−－–—]"#, with: "-", options: .regularExpression).replacingOccurrences(of: #"\s+"#, with: "", options: .regularExpression)
                guard let amount = Money.parse(clean.replacingOccurrences(of: "-", with: "")) else { continue }
                let preceding = rows[..<index].last { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
                let amountOnly = withoutTrailingAmount(row).isEmpty
                if discountRow(row) || (amountOnly && discountRow(preceding) && matches(amountPattern, preceding).isEmpty) { continue }
                let explicitPaid = explicitPaidRow(row)
                if paymentSummary && index >= summaryDetailsStart && !explicitPaid { continue }
                let height = grouped[index].map(\.height).max() ?? 0.02
                var score = height * 1000 + (clean.hasPrefix("-") ? 8.0 : 0) + (index < rows.count / 2 ? 10 : 0)
                if explicitPaid { score += 200 }
                if paymentSummary, let success = successRow, index > success && index < summaryDetailsStart && amountOnly { score += 300 }
                if row.contains("订单金额") || row.contains("原价") || (row.trimmingCharacters(in: .whitespaces) == match && preceding.contains("订单金额")) { score -= 100 }
                scored.append((amount, score, index))
            }
        }
        scored.sort { $0.1 > $1.1 }
        let amount = scored.first?.0
        if amount == nil { warnings.append("未识别到实付金额，请填写。") }
        else if scored.count > 1, abs(scored[0].1 - scored[1].1) < 5, scored[0].0 != scored[1].0 { warnings.append("页面包含多个相近金额，请确认实付金额。") }
        let timeText = field(["支付时间", "付款时间", "交易时间"])
        let datePattern = #"\d{4}[-年/]\s*\d{1,2}[-月/]\s*\d{1,2}日?\s+\d{1,2}:\d{2}(?::\d{2})?"#
        var paidAt: Date?
        if let rawDate = matches(datePattern, timeText.isEmpty ? full : timeText).first {
            let normalized = rawDate.replacingOccurrences(of: "年", with: "-").replacingOccurrences(of: "月", with: "-").replacingOccurrences(of: "日", with: "").replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            paidAt = BookCalendar.date(normalized) ?? BookCalendar.date(normalized, format: "yyyy-M-d H:mm")
        }
        if paidAt == nil { warnings.append("未识别到支付时间，暂填当前时间，请核对。") }
        var merchant = field(["商户全称", "商家名称", "商户名称"])
        if merchant.isEmpty, paymentSummary, let amountRow = successRow {
            let methodRow = rows.indices.first { index in index > amountRow && ["付款方式", "支付方式"].contains(where: { rows[index].trimmingCharacters(in: .whitespaces).hasPrefix($0) }) } ?? rows.count
            let end = min(methodRow, promotionalStart)
            // Some success pages place the platform merchant and original amount below the main amount.
            if amountRow + 1 < end {
                for index in (amountRow + 1)..<end {
                    let row = rows[index].trimmingCharacters(in: .whitespaces)
                    if discountRow(row) || labels.contains(where: { row.hasPrefix($0) }) || ["实付", "付款金额", "支付金额", "成功", "完成"].contains(where: { row.contains($0) }) { continue }
                    let name = withoutTrailingAmount(row)
                    let nextIsAmount = index + 1 < end && rows[index + 1].trimmingCharacters(in: .whitespaces).range(of: "^" + amountPattern + #"\s*元?$"#, options: .regularExpression) != nil
                    if name.range(of: #"[\p{Han}A-Za-z]"#, options: .regularExpression) != nil && (name != row || row.contains("平台商户") || nextIsAmount) { merchant = name; break }
                }
            }
        }
        if merchant.isEmpty, let amountRow = scored.first?.2, amountRow > 0 {
            let exclusions = ["账单", "全部", "返回", "交易成功", "支付成功", "付款成功", "中国移动", "中国联通", "中国电信", "配送中", "送达", "完成", "退款成功", "支付失败", "待支付", "支付处理中"]
            merchant = rows.prefix(amountRow).reversed().first { row in
                !isInterfaceControl(row) && !labels.contains(where: { row.trimmingCharacters(in: .whitespaces).hasPrefix($0) }) && !exclusions.contains(where: { row.contains($0) }) && row.range(of: #"[\p{Han}A-Za-z]"#, options: .regularExpression) != nil && !row.contains("订单")
            } ?? ""
        }
        if merchant.isEmpty { merchant = field(["收款方全称", "收款方", "收款商户"]) }
        merchant = chineseBrand(withoutTrailingAmount(merchant))
        let product = field(["商品说明", "商品名称", "商品", "交易说明"], continuation: true)
        let title = chineseBrand(product.replacingOccurrences(of: #"\s*[-－−–—]\s*(美团|Meituan)\s*App.*$"#, with: "", options: [.regularExpression, .caseInsensitive]).replacingOccurrences(of: #"\s*\d{18,}.*$"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines))
        if !title.isEmpty && title.range(of: #"\p{Han}"#, options: .regularExpression) == nil && title.range(of: "[A-Za-z]", options: .regularExpression) != nil { warnings.append("商品名称为英文，已保留原文，可手动修改为中文。") }
        if paymentSummary && title.isEmpty { warnings.append("页面未提供商品明细，可补充名称或直接点选分类。") }
        let method = field(["付款方式", "支付方式"]).trimmingCharacters(in: CharacterSet(charactersIn: " >›ⓘ"))
        let transactionID = field(["交易单号", "交易订单号", "订单号"]).replacingOccurrences(of: " ", with: "")
        var notes: [String] = []
        if !product.isEmpty { notes.append("商品：" + product) }
        let orderAmount = field(["订单金额"])
        if !orderAmount.isEmpty { notes.append("订单金额：" + orderAmount) }
        let receiver = field(["收款方全称"])
        if !receiver.isEmpty && receiver != merchant { notes.append("收款方：" + receiver) }
        for row in rows where ["抵扣", "优惠", "福利金"].contains(where: { row.contains($0) }) { notes.append(row) }
        let kind: EntryKind = compact.contains("退款成功") || compact.contains("已退款") ? .refund : .expense
        let category = classify(text: title + " " + merchant, at: paidAt ?? capturedAt)
        if merchant.isEmpty { warnings.append("商户信息缺失，可手动补充。") }
        return .init(amount: amount, paidAt: paidAt ?? capturedAt, title: title, merchant: merchant, categoryID: category, channel: channel, paymentMethod: method, transactionID: transactionID, note: notes.joined(separator: "\n"), originalText: full, kind: kind, warnings: warnings)
    }
    public static func classify(text: String, at date: Date) -> String {
        let rules: [(String, [String])] = [
            ("daily", ["桶装水", "饮用水", "矿泉水", "超市", "便利店", "日用品", "百货", "京东", "淘宝"]),
            ("snacks", ["奶茶", "咖啡", "果茶", "甜品", "蛋糕", "饮品", "零食"]),
            ("transport", ["地铁", "公交", "打车", "滴滴", "高铁", "铁路", "加油", "停车", "出行"]),
            ("health", ["医院", "药房", "药店", "诊所", "体检"]),
            ("housing", ["房租", "水费", "电费", "燃气", "物业", "宽带"]),
            ("education", ["书店", "课程", "培训", "教材"]),
            ("fun", ["电影", "影院", "游戏", "KTV", "门票", "娱乐"])
        ]
        for (category, words) in rules where words.contains(where: { text.localizedCaseInsensitiveContains($0) }) { return category }
        if ["餐", "饭", "面馆", "食堂", "烧烤", "火锅", "美团", "饿了么", "小吃", "包子", "粥"].contains(where: { text.contains($0) }) {
            let hour = BookCalendar.calendar.component(.hour, from: date)
            return hour < 5 ? "latenight" : hour < 11 ? "breakfast" : hour < 17 ? "lunch" : "dinner"
        }
        return "other"
    }
    private static func matches(_ pattern: String, _ text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }
}
