//
//  BankStatementExportEngine.swift
//  PortfolioTracker
//
//  Builds period-scoped Bank Account transaction snapshots (Monthly, Yearly,
//  or Custom Period), exports multi-sheet `.xlsx` workbooks for LLM/Excel
//  comparison against official bank statements, and generates reconciliation prompts.
//

import Foundation

enum BankExportPeriodMode: String, CaseIterable, Identifiable {
    case monthly = "Monthly"
    case yearly = "Year"
    case custom = "Custom Period"

    var id: String { rawValue }
}

enum BankYearlyBasis: String, CaseIterable, Identifiable {
    case financialYear = "Financial Year (Apr–Mar)"
    case calendarYear = "Calendar Year (Jan–Dec)"

    var id: String { rawValue }
}

struct BankStatementExportRow: Identifiable {
    let id: UUID
    let transaction: BankTransaction
    let runningBalance: Decimal
}

struct BankExportTypeBreakdownRow: Identifiable {
    var id: String { "\(type.rawValue)|\(side.rawValue)" }
    let type: BankTransactionType
    let side: LedgerEntrySide
    let count: Int
    let total: Decimal
}

struct BankStatementExportSnapshot {
    let account: BankAccount
    let periodMode: BankExportPeriodMode
    let periodLabel: String
    let filenameSlug: String
    let startDate: Date
    let endDate: Date
    let openingBalance: Decimal
    let implicitOpeningInPeriod: Decimal
    let closingBalance: Decimal
    let totalCredits: Decimal
    let totalDebits: Decimal
    let creditCount: Int
    let debitCount: Int
    let rows: [BankStatementExportRow]
    let typeBreakdown: [BankExportTypeBreakdownRow]

    var netMovement: Decimal {
        totalCredits - totalDebits
    }
}

enum BankStatementExportEngine {

    private static let isoDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.locale = Locale(identifier: "en_US_POSIX")
        return df
    }()

    private static let timestampFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        df.locale = Locale(identifier: "en_US_POSIX")
        return df
    }()

    // MARK: - Date Range Helpers

    static func monthDateRange(year: Int, month: Int, calendar: Calendar = .current) -> (start: Date, end: Date, label: String, slug: String) {
        let comps = DateComponents(year: year, month: month, day: 1)
        let start = calendar.date(from: comps).map { calendar.startOfDay(for: $0) } ?? calendar.startOfDay(for: Date())
        let range = calendar.range(of: .day, in: .month, for: start) ?? (1..<32)
        let endDay = range.count
        let end = calendar.date(from: DateComponents(year: year, month: month, day: endDay))
            .map { calendar.startOfDay(for: $0) } ?? start

        let labelDF = DateFormatter()
        labelDF.dateFormat = "MMMM yyyy"
        labelDF.locale = Locale(identifier: "en_US_POSIX")

        let slugDF = DateFormatter()
        slugDF.dateFormat = "MMM_yyyy"
        slugDF.locale = Locale(identifier: "en_US_POSIX")

        return (start, end, labelDF.string(from: start), slugDF.string(from: start))
    }

    static func yearDateRange(year: Int, basis: BankYearlyBasis, calendar: Calendar = .current) -> (start: Date, end: Date, label: String, slug: String) {
        switch basis {
        case .financialYear:
            let fyRange = BankingCalculator.indianFYDateRange(startYear: year, calendar: calendar)
            let start = calendar.startOfDay(for: fyRange.start)
            let end = calendar.startOfDay(for: fyRange.end)
            let endShort = (year + 1) % 100
            let label = String(format: "FY %d-%02d (Apr %d – Mar %d)", year, endShort, year, year + 1)
            let slug = String(format: "FY_%d-%02d", year, endShort)
            return (start, end, label, slug)

        case .calendarYear:
            let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)).map { calendar.startOfDay(for: $0) } ?? Date()
            let end = calendar.date(from: DateComponents(year: year, month: 12, day: 31)).map { calendar.startOfDay(for: $0) } ?? Date()
            return (start, end, "Calendar Year \(year)", "CY_\(year)")
        }
    }

    static func customDateRange(startDate: Date, endDate: Date, calendar: Calendar = .current) -> (start: Date, end: Date, label: String, slug: String) {
        let s = calendar.startOfDay(for: min(startDate, endDate))
        let e = calendar.startOfDay(for: max(startDate, endDate))
        let sStr = isoDateFormatter.string(from: s)
        let eStr = isoDateFormatter.string(from: e)
        return (s, e, "\(sStr) to \(eStr)", "\(sStr)_to_\(eStr)")
    }

    // MARK: - Snapshot Builder

    static func buildSnapshot(
        account: BankAccount,
        periodMode: BankExportPeriodMode,
        periodLabel: String,
        filenameSlug: String,
        startDate: Date,
        endDate: Date,
        calendar: Calendar = .current
    ) -> BankStatementExportSnapshot {
        let periodStart = calendar.startOfDay(for: min(startDate, endDate))
        let normalizedEnd = calendar.startOfDay(for: max(startDate, endDate))
        let dayAfterEnd = calendar.date(byAdding: .day, value: 1, to: normalizedEnd) ?? normalizedEnd.addingTimeInterval(86400)

        let sortedAll = account.transactions.sorted {
            if $0.transactionDate == $1.transactionDate {
                return $0.createdAt < $1.createdAt
            }
            return $0.transactionDate < $1.transactionDate
        }

        let hasOpeningTx = sortedAll.contains { $0.transactionType == .openingBalance }

        var openingBalance = Decimal.zero
        var implicitOpeningInPeriod = Decimal.zero

        if !hasOpeningTx {
            if account.openingBalanceDate < periodStart {
                openingBalance += account.openingBalance
            } else if account.openingBalanceDate < dayAfterEnd {
                implicitOpeningInPeriod = account.openingBalance
            }
        }

        let priorTxs = sortedAll.filter { $0.transactionDate < periodStart }
        for tx in priorTxs {
            openingBalance += tx.signedAmount
        }
        openingBalance = openingBalance.rounded(scale: 2)

        let periodTxs = sortedAll.filter { $0.transactionDate >= periodStart && $0.transactionDate < dayAfterEnd }

        var running = (openingBalance + implicitOpeningInPeriod).rounded(scale: 2)
        var exportRows: [BankStatementExportRow] = []
        var totalCredits = Decimal.zero
        var totalDebits = Decimal.zero
        var creditCount = 0
        var debitCount = 0

        struct BreakdownAcc {
            let type: BankTransactionType
            let side: LedgerEntrySide
            var count: Int = 0
            var total: Decimal = .zero
        }
        var breakdownMap: [String: BreakdownAcc] = [:]

        for tx in periodTxs {
            running = (running + tx.signedAmount).rounded(scale: 2)
            exportRows.append(
                BankStatementExportRow(
                    id: tx.id,
                    transaction: tx,
                    runningBalance: running
                )
            )
            if tx.entrySide == .credit {
                totalCredits += tx.amount
                creditCount += 1
            } else {
                totalDebits += tx.amount
                debitCount += 1
            }
            let key = "\(tx.transactionType.rawValue)|\(tx.entrySide.rawValue)"
            var acc = breakdownMap[key] ?? BreakdownAcc(type: tx.transactionType, side: tx.entrySide)
            acc.count += 1
            acc.total += tx.amount
            breakdownMap[key] = acc
        }

        let breakdown = breakdownMap.values
            .map {
                BankExportTypeBreakdownRow(
                    type: $0.type,
                    side: $0.side,
                    count: $0.count,
                    total: $0.total.rounded(scale: 2)
                )
            }
            .sorted {
                if $0.side != $1.side {
                    return $0.side == .credit
                }
                return $0.total > $1.total
            }

        return BankStatementExportSnapshot(
            account: account,
            periodMode: periodMode,
            periodLabel: periodLabel,
            filenameSlug: filenameSlug,
            startDate: periodStart,
            endDate: normalizedEnd,
            openingBalance: openingBalance,
            implicitOpeningInPeriod: implicitOpeningInPeriod.rounded(scale: 2),
            closingBalance: running,
            totalCredits: totalCredits.rounded(scale: 2),
            totalDebits: totalDebits.rounded(scale: 2),
            creditCount: creditCount,
            debitCount: debitCount,
            rows: exportRows,
            typeBreakdown: breakdown
        )
    }

    // MARK: - Filename & XLSX Generation

    static func defaultFilename(for snapshot: BankStatementExportSnapshot) -> String {
        let rawBase = "\(snapshot.account.bankName)_\(snapshot.account.nickname)"
        let safeAccount = rawBase
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "_")
        let safeSlug = snapshot.filenameSlug
            .components(separatedBy: CharacterSet(charactersIn: "/\\:?*|\"<> "))
            .filter { !$0.isEmpty }
            .joined(separator: "_")
        return "\(safeAccount.isEmpty ? "BankAccount" : safeAccount)_\(safeSlug).xlsx"
    }

    static func generateXLSXData(snapshot: BankStatementExportSnapshot) -> Data? {
        // Sheet 1: Transactions (pure tabular layout starting on row 1 for clean LLM / pandas / Excel / re-import use)
        var txRows: [[XLSXCellValue]] = [
            [
                .string("Date"),
                .string("Type"),
                .string("Direction"),
                .string("Amount"),
                .string("Credit"),
                .string("Debit"),
                .string("Running Balance"),
                .string("Description"),
                .string("Reference"),
                .string("Notes"),
                .string("Transaction ID")
            ]
        ]

        for row in snapshot.rows {
            let tx = row.transaction
            let dateStr = isoDateFormatter.string(from: tx.transactionDate)
            let isCredit = tx.entrySide == .credit
            let creditCell: XLSXCellValue = isCredit ? .currency(tx.amount.doubleValue) : .empty
            let debitCell: XLSXCellValue = !isCredit ? .currency(tx.amount.doubleValue) : .empty

            txRows.append([
                .string(dateStr),
                .string(tx.transactionType.rawValue),
                .string(tx.entrySide.rawValue),
                .currency(tx.amount.doubleValue),
                creditCell,
                debitCell,
                .currency(row.runningBalance.doubleValue),
                .string(tx.txDescription),
                .string(tx.referenceNumber ?? ""),
                .string(tx.notes ?? ""),
                .string(tx.id.uuidString)
            ])
        }

        let txSheet = XLSXWorksheetSpec(
            name: "Transactions",
            rows: txRows,
            columnWidths: [13, 24, 11, 15, 15, 15, 17, 40, 22, 28, 38],
            hasHeaderRow: true
        )

        // Sheet 2: Summary & Totals (for LLM verification & human audit)
        var summaryRows: [[XLSXCellValue]] = [
            [.string("Field"), .string("Value")],
            [.string("Bank Name"), .string(snapshot.account.bankName)],
            [.string("Account Nickname"), .string(snapshot.account.nickname)],
            [.string("Account Number (Masked)"), .string(snapshot.account.maskedAccountNumber)],
            [.string("Account Type"), .string(snapshot.account.accountType.rawValue)],
            [.string("Export Period Mode"), .string(snapshot.periodMode.rawValue)],
            [.string("Period Label"), .string(snapshot.periodLabel)],
            [.string("Period Start Date"), .string(isoDateFormatter.string(from: snapshot.startDate))],
            [.string("Period End Date"), .string(isoDateFormatter.string(from: snapshot.endDate))],
            [.string("Period Opening Balance (INR)"), .currency(snapshot.openingBalance.doubleValue)]
        ]

        if snapshot.implicitOpeningInPeriod != .zero {
            summaryRows.append([
                .string("Account Opening Balance Entered Within Period (INR)"),
                .currency(snapshot.implicitOpeningInPeriod.doubleValue)
            ])
        }

        summaryRows.append(contentsOf: [
            [.string("Total Credits (INR)"), .currency(snapshot.totalCredits.doubleValue)],
            [.string("Total Debits (INR)"), .currency(snapshot.totalDebits.doubleValue)],
            [.string("Net Period Change (INR)"), .currency(snapshot.netMovement.doubleValue)],
            [.string("Period Closing Balance (INR)"), .currency(snapshot.closingBalance.doubleValue)],
            [.string("Transaction Count"), .number(Double(snapshot.rows.count))],
            [.string("Credit Entry Count"), .number(Double(snapshot.creditCount))],
            [.string("Debit Entry Count"), .number(Double(snapshot.debitCount))],
            [.string("Current Total Account Balance (INR)"), .currency(snapshot.account.currentBalance.doubleValue)],
            [.string("Generated At"), .string(timestampFormatter.string(from: Date()))]
        ])

        if !snapshot.typeBreakdown.isEmpty {
            summaryRows.append([])
            summaryRows.append([
                .string("Transaction Type"),
                .string("Direction"),
                .string("Entry Count"),
                .string("Total Amount (INR)")
            ])
            for item in snapshot.typeBreakdown {
                summaryRows.append([
                    .string(item.type.rawValue),
                    .string(item.side.rawValue),
                    .number(Double(item.count)),
                    .currency(item.total.doubleValue)
                ])
            }
        }

        let summarySheet = XLSXWorksheetSpec(
            name: "Summary & Totals",
            rows: summaryRows,
            columnWidths: [34, 34, 15, 20],
            hasHeaderRow: true
        )

        return XLSXWriter.generateWorkbook(sheets: [txSheet, summarySheet])
    }

    // MARK: - Tailored LLM Comparison Prompt

    static func generateLLMReconciliationPrompt(for snapshot: BankStatementExportSnapshot) -> String {
        let startStr = isoDateFormatter.string(from: snapshot.startDate)
        let endStr = isoDateFormatter.string(from: snapshot.endDate)
        let account = snapshot.account

        let allowedCredits = BankTransactionType.allCases
            .filter { ($0.defaultSide == .credit || $0 == .adjustment) && $0 != .openingBalance && $0 != .fdRenewal }
            .map(\.rawValue)
            .joined(separator: ", ")
        let allowedDebits = BankTransactionType.allCases
            .filter { ($0.defaultSide == .debit || $0 == .adjustment) && $0 != .openingBalance && $0 != .fdRenewal }
            .map(\.rawValue)
            .joined(separator: ", ")

        return """
        I am attaching two files to reconcile and verify my bank ledger:
        1. **PortfolioTracker App Export (.xlsx)** — My recorded transactions from my tracker app (attached `.xlsx` with `Transactions` and `Summary & Totals` tabs).
        2. **Official Bank Statement (PDF / CSV / Excel)** — The actual bank statement from the bank.

        ### Account & Export Context
        - Bank: \(account.bankName)
        - Account Nickname: \(account.nickname) (\(account.maskedAccountNumber))
        - Period: \(snapshot.periodLabel) (\(startStr) to \(endStr))
        - App Period Opening Balance: \(snapshot.openingBalance.formattedINR())
        - App Total Credits (\(snapshot.creditCount)): \(snapshot.totalCredits.formattedINR())
        - App Total Debits (\(snapshot.debitCount)): \(snapshot.totalDebits.formattedINR())
        - App Period Closing Balance: \(snapshot.closingBalance.formattedINR())

        ### What I Need You To Do
        Compare EVERY transaction between \(startStr) and \(endStr) across the attached PortfolioTracker `.xlsx` export and the official Bank Statement, and report mismatches under these headings:

        1. **Balance Check**:
           - Compare Opening Balance, Total Credits, Total Debits, and Closing Balance between the bank statement and the app export.
           - Quantify the exact net discrepancy (if any).
        2. **Missing in App** (Present in Official Bank Statement, Missing in App `.xlsx`):
           - List Date, Credit/Debit, Amount, Bank Narration, and Reference/UTR.
        3. **Extra / Missing in Bank** (Present in App `.xlsx`, Not Found in Bank Statement):
           - List Date, Type, Credit/Debit, Amount, Description, and Transaction ID so I can inspect or delete duplicates/errors.
        4. **Amount, Date, or Side Mismatches**:
           - Entries that appear on both sides (matching reference or close date/narration) but differ in amount, Credit vs Debit direction, or have a date shift (> 1 day).
        5. **Ready-to-Import CSV for Missing Entries**:
           - If there are entries **Missing in App**, generate a downloadable CSV block with ONLY those missing entries using these exact columns:
             `Date,Type,Direction,Amount,TDS,Description,Reference,Notes`
           - Rules for the CSV:
             - `Date` as `YYYY-MM-DD`, `Amount` and `TDS` as plain numbers without currency symbols or commas, `Direction` as `Credit` or `Debit`.
             - Allowed `Type` for `Credit`: \(allowedCredits)
             - Allowed `Type` for `Debit`: \(allowedDebits)
             - Use `Interest Credit` ONLY for bank savings account interest credits; classify dividend/salary/rental/refund/redemption/transfer credits appropriately.
        """
    }
}
