//
//  BankStatementImportEngine.swift
//  PortfolioTracker
//
//  LLM prompt generation, smart statement parsing, multi-pass duplicate
//  detection, and bank transaction import data models.
//

import Foundation
import SwiftData
import SwiftUI

enum BankImportField: String, CaseIterable, Identifiable {
    case ignore = "Ignore Column"
    case date = "Transaction Date"
    case transactionType = "Transaction Type"
    case direction = "Direction (Credit / Debit)"
    case amount = "Amount"
    case creditAmount = "Credit / Deposit Amount"
    case debitAmount = "Debit / Withdrawal Amount"
    case tds = "TDS Amount"
    case description = "Description / Narration"
    case reference = "Reference / UTR #"
    case notes = "Notes"

    var id: String { rawValue }
}

enum BankDuplicateStatus: Equatable {
    case none
    case referenceMatch(BankTransaction)
    case exact(BankTransaction)
    case fuzzyDateShift(BankTransaction, Date)
    case inFileDuplicate(Int)

    var isDuplicate: Bool {
        switch self {
        case .none: return false
        case .referenceMatch, .exact, .fuzzyDateShift, .inFileDuplicate: return true
        }
    }

    var badgeText: String {
        switch self {
        case .none:
            return "NEW"
        case .referenceMatch:
            return "DUP (REF MATCH)"
        case .exact:
            return "EXACT DUP"
        case .fuzzyDateShift(_, let matchDate):
            return "SHIFTED DUP (\(matchDate.formatted(date: .numeric, time: .omitted)))"
        case .inFileDuplicate(let rowNum):
            return "FILE DUP (ROW \(rowNum))"
        }
    }

    var badgeColor: Color {
        switch self {
        case .none: return AppTheme.profit
        case .referenceMatch, .exact: return AppTheme.warning
        case .fuzzyDateShift: return .orange
        case .inFileDuplicate: return .purple
        }
    }

    static func == (lhs: BankDuplicateStatus, rhs: BankDuplicateStatus) -> Bool {
        switch (lhs, rhs) {
        case (.none, .none):
            return true
        case (.referenceMatch(let a), .referenceMatch(let b)):
            return a.id == b.id
        case (.exact(let a), .exact(let b)):
            return a.id == b.id
        case (.fuzzyDateShift(let a1, let d1), .fuzzyDateShift(let a2, let d2)):
            return a1.id == a2.id && d1 == d2
        case (.inFileDuplicate(let r1), .inFileDuplicate(let r2)):
            return r1 == r2
        default:
            return false
        }
    }
}

struct ParsedBankImportRow: Identifiable {
    let id = UUID()
    let rowIndex: Int
    let rawData: [String]

    var date: Date?
    var rawTypeString: String = ""
    var transactionType: BankTransactionType = .deposit
    var entrySide: LedgerEntrySide = .credit
    var amount: Decimal?
    var tdsAmount: Decimal = .zero
    var descriptionText: String = ""
    var referenceNumber: String?
    var notes: String?
    var counterpartyAccountId: UUID? = nil
    var linkedCounterpartyTransactionId: UUID? = nil

    var duplicateStatus: BankDuplicateStatus = .none
    var isSelected: Bool = true
    var validationError: String?

    var isValid: Bool {
        validationError == nil && date != nil && (amount ?? .zero) > .zero
    }

    var isPairedTransfer: Bool {
        (transactionType == .bankTransferOut || transactionType == .bankTransferIn) && counterpartyAccountId != nil
    }
}

struct LinkedExistingTransferUndoRecord {
    let importedTxId: UUID
    let existingPeerTxId: UUID
    let previousPeerTypeRaw: String
}

struct BankPostImportReport: Identifiable {
    let id = UUID()
    var accountName: String
    var totalImportedCount: Int = 0
    var creditCount: Int = 0
    var debitCount: Int = 0
    var pairedTransferCount: Int = 0
    var totalCreditAmount: Decimal = .zero
    var totalDebitAmount: Decimal = .zero
    var skippedDuplicateCount: Int = 0
    var typeCounts: [String: Int] = [:]
    var typeTotals: [String: Decimal] = [:]
    var insertedTransactionIDs: [UUID] = []
    var linkedExistingTransfers: [LinkedExistingTransferUndoRecord] = []
    var updatedAccountBalance: Decimal = .zero

    var netImpact: Decimal {
        totalCreditAmount - totalDebitAmount
    }
}

enum BankStatementImportEngine {

    // MARK: - Copy-Pastable Detailed LLM Prompt

    static func generateLLMPrompt(
        for account: BankAccount,
        startDate: Date,
        endDate: Date,
        existingTransactions: [BankTransaction]
    ) -> String {
        let isoFormatter = DateFormatter()
        isoFormatter.dateFormat = "yyyy-MM-dd"
        isoFormatter.locale = Locale(identifier: "en_US_POSIX")

        let startStr = isoFormatter.string(from: min(startDate, endDate))
        let endStr = isoFormatter.string(from: max(startDate, endDate))

        let latestExistingDateStr: String = {
            if let latest = existingTransactions.map(\.transactionDate).max() {
                return isoFormatter.string(from: latest)
            }
            return "None yet"
        }()

        let creditTypesList = BankTransactionType.manualCreditTypes(forCashAccount: account.isCashInHand || account.accountType == .cash)
            .map(\.rawValue)
            .joined(separator: ", ")
        let debitTypesList = BankTransactionType.manualDebitTypes(forCashAccount: account.isCashInHand || account.accountType == .cash)
            .map(\.rawValue)
            .joined(separator: ", ")

        return """
        You are an expert financial data parser. Convert the bank statement / transaction history I provide below into a clean, import-ready **CSV** (and if your environment supports file downloads, also generate a downloadable `.csv` or Excel `.xlsx` file) for the **PortfolioTracker** iOS app.

        ## 1. Target Bank Account & Date Range
        - **Bank**: \(account.bankName)
        - **Account Nickname**: \(account.nickname) (\(account.accountType.rawValue))
        - **Masked Account #**: \(account.maskedAccountNumber)
        - **Currency**: INR
        - **Requested Date Range**: `\(startStr)` to `\(endStr)` (inclusive)
        - **Latest Entry Already in App**: \(latestExistingDateStr)

        ONLY include actual posted transactions whose date falls within `\(startStr)` to `\(endStr)`. Do NOT invent entries, do NOT include opening/closing/brought-forward summary lines, and do NOT include failed transactions that never settled.

        ## 2. Exact Required CSV / Excel Header
        Use these exact column names in Row 1 (comma-separated, wrap text containing commas in double quotes `"`):
        `Date,Type,Direction,Amount,TDS,Description,Reference,Notes`

        ### Column Rules
        1. **`Date`**: Strictly `YYYY-MM-DD` (e.g., `2026-12-15`).
        2. **`Direction`**: Strictly either `Credit` (money entering account) or `Debit` (money leaving account).
        3. **`Amount`**: Positive decimal number with no currency symbol and no commas (e.g., `15420.50`).
           - For `Interest Credit` / `FD Interest Payout`, if TDS is shown separately or combined, put the **Gross** amount in `Amount` and the TDS amount in `TDS` (the app calculates `Net = Amount - TDS`).
           - For all other transaction types, put the exact transaction amount in `Amount` and `0` in `TDS`.
        4. **`TDS`**: Positive decimal number (`0` when none).
        5. **`Type`**: Choose the **exact** matching name from the allowed lists below by judging the bank narration carefully:
           - **Allowed Credit Types** (`Direction` = `Credit`):
             - `Salary / Income Credit` -> Payroll, monthly salary, employer NEFT/IMPS, stipend
             - `Interest Credit` -> Bank **savings account interest only** (`SBINT`, `INT PD`, `INTEREST CREDIT`, quarterly SB interest). IMPORTANT: Do NOT use `Interest Credit` for dividends, rental income, refunds, or broker payouts.
             - `FD Interest Payout` -> Fixed deposit / term deposit periodic interest payout credited to savings (`FD INT`, `TD INT`)
             - `Dividend / Payout Credit` -> Company stock/MF dividend credits (`DIV`, `ACH CR DIV`, `NACH` dividend/company distribution)
             - `Refund / Cashback` -> Merchant refunds, failed-txn reversals, credit card/UPI cashback
             - `Reimbursement` -> Office/travel/medical expense reimbursement
             - `Rental / Side Income` -> Rental credit, consulting/freelance income
             - `Loan / Borrowed Credit` -> Loan disbursement or borrowed funds credited
             - `Investment Redemption` -> Payouts/withdrawals from brokers or mutual funds (`ZERODHA`, `GROWW`, `IBKR`, `VESTED`, `KUVERA`, `CAMS`, `KFINTECH`, `ICCL`, `CLEARING`)
             - `Bank Transfer In` -> Internal transfer clearly coming from my own other bank account (`SELF`, own name transfer)
             - `Deposit` -> General/UPI/IMPS/NEFT/cash credit when none of the more specific credit types clearly apply
             *(All allowed Credit strings: \(creditTypesList))*
           - **Allowed Debit Types** (`Direction` = `Debit`):
             - `UPI / Online Transfer Out` -> UPI, IMPS, NEFT payments to merchants or people
             - `Bill / Utility Payment` -> Electricity, water, gas, broadband, mobile recharge, DTH, Fastag
             - `Subscription / Auto-Debit` -> OTT, Apple/Google, cloud services, recurring SaaS/utility auto-debit
             - `EMI / Loan Repayment` -> Loan EMI, ECS/NACH EMI debit
             - `Insurance Premium` -> LIC, term/health/motor insurance payment
             - `Tax / Advance Tax` -> Income tax, advance tax, GST, challan
             - `ATM / Branch Cash Withdrawal` -> ATM cash withdrawal (`ATM WDL`, `CASH WDL`)
             - `Bank Charges` -> SMS fee, debit card annual fee, IMPS/NEFT charges, minimum balance fee, GST on charges
             - `TDS Deduction` -> Standalone TDS debit entry
             - `Investment Outflow` -> Money transferred to stock broker or MF/SIP purchase (`ZERODHA`, `GROWW`, `INDMONEY`, `IBKR`, `NSE`, `BSE`, `ICCL`, `CAMS`, `KFINTECH`)
             - `Bank Transfer Out` -> Internal transfer clearly going to my own other bank account (`SELF`, own name transfer)
             - `Withdrawal` -> General debit when none of the more specific debit types clearly apply
             *(All allowed Debit strings: \(debitTypesList))*
           - **Flexible**: `Adjustment` (only for rare manual reconciliation/rounding corrections).
        6. **`Description`** *(CRITICAL — applies to BOTH Credits and Debits)*:
           - Write a **clean, concise, human-readable description** for EVERY row (especially **Credits** as well as Debits!).
           - Parse unreadable bank codes (`ACH-CR-TCS-DIV` -> `"TCS Dividend Credit"`, `NEFT-SALARY-ACME` -> `"Salary from Acme Corp"`, `SBINT 01OCT-31DEC` -> `"Quarterly Savings Interest"`, `UPI/98123/SWIGGY` -> `"Swiggy Order"`, `IMPS/SELF/HDFC` -> `"Transfer to HDFC Savings"`).
           - Include the payer/source for credits and payee/merchant/purpose for debits.
        7. **`Reference`**: Extract the UTR, UPI Ref ID, IMPS Ref, NEFT Ref, or Cheque number from narration if present; leave blank if absent (helps the app guarantee zero duplicate imports).
        8. **`Notes`**: Optional helpful context or trimmed original bank narration for manual verification. Leave blank if unnecessary.

        ## 3. Formatting & Duplicate Safety Rules
        - Sort rows chronologically from oldest to newest (`Date` ascending).
        - One row per real settlement event (if a pending hold never settled or has 0 amount, omit it).
        - Output:
          1. A valid CSV inside a single ```csv code block (or downloadable `.csv` / `.xlsx` file).
          2. Below the CSV, give a brief summary of total Credits, total Debits, and any ambiguous narrations you flagged for review in `Notes`.

        Here is my bank statement data for `\(startStr)` to `\(endStr)`:
        [PASTE BANK STATEMENT TEXT / SCREENSHOT / PDF / CSV HERE]
        """
    }

    // MARK: - Sample CSV Template

    static func sampleCSV() -> String {
        """
        Date,Type,Direction,Amount,TDS,Description,Reference,Notes
        2026-12-01,Salary / Income Credit,Credit,145000.00,0,"Monthly Salary - Acme Tech","NEFT000918273","Payroll Credit"
        2026-12-03,UPI / Online Transfer Out,Debit,845.50,0,"Swiggy Dinner Order","UPI6338901122","UPI payment"
        2026-12-05,Bill / Utility Payment,Debit,2480.00,0,"BESCOM Electricity Bill","BBPS88210019","Monthly power bill"
        2026-12-10,Dividend / Payout Credit,Credit,1250.00,0,"Infosys Interim Dividend","ACHCR4410092","Equity dividend credited to bank"
        2026-12-15,Bank Transfer Out,Debit,25000.00,0,"Transfer to HDFC Savings","IMPS55220198","Self account transfer"
        2026-12-20,Interest Credit,Credit,1850.00,0,"Q3 Savings Interest Credit","SBINT2026Q3","Quarterly bank interest"
        """
    }

    // MARK: - Inference Helpers

    static func parseDecimal(_ input: String) -> Decimal? {
        let cleaned = input
            .replacingOccurrences(of: "₹", with: "")
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: "INR", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "\"", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        return Decimal(string: cleaned)
    }

    static func inferDirection(rawType: String, rawDirection: String?, creditAmt: Decimal?, debitAmt: Decimal?) -> LedgerEntrySide? {
        if let dirStr = rawDirection?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !dirStr.isEmpty {
            if dirStr.contains("credit") || dirStr == "cr" || dirStr == "c" || dirStr == "+" || dirStr == "in" || dirStr == "deposit" {
                return .credit
            }
            if dirStr.contains("debit") || dirStr == "dr" || dirStr == "d" || dirStr == "-" || dirStr == "out" || dirStr == "withdrawal" {
                return .debit
            }
        }
        if let cr = creditAmt, cr > .zero, (debitAmt ?? .zero) <= .zero {
            return .credit
        }
        if let dr = debitAmt, dr > .zero, (creditAmt ?? .zero) <= .zero {
            return .debit
        }
        if !rawType.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let inferred = inferTransactionType(rawType: rawType, description: "", directionHint: nil)
            return inferred.defaultSide
        }
        return nil
    }

    static func inferTransactionType(
        rawType: String,
        description: String,
        directionHint: LedgerEntrySide?
    ) -> BankTransactionType {
        let trimmed = rawType.trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = BankTransactionType(rawValue: trimmed) {
            return exact
        }
        if let ciMatch = BankTransactionType.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return ciMatch
        }

        let combined = "\(trimmed) \(description)".lowercased()

        if combined.contains("opening balance") { return .openingBalance }
        if combined.contains("fd interest") || combined.contains("td int") { return .fdInterestPayout }
        if combined.contains("fd closure") || combined.contains("fd maturity") { return .fdClosure }
        if combined.contains("fd creation") || combined.contains("open fd") { return .fdCreation }
        if combined.contains("salary") || combined.contains("payroll") || combined.contains("stipend") { return .salaryCredit }
        if combined.contains("dividend") || combined.contains("ach cr") || combined.contains("ach-cr") {
            return directionHint == .debit ? .withdrawal : .dividendCredit
        }
        if combined.contains("refund") || combined.contains("cashback") || combined.contains("reversal") || combined.contains(" rev ") {
            return directionHint == .debit ? .withdrawal : .refundCashback
        }
        if combined.contains("reimburse") || combined.contains("reimb") { return .reimbursement }
        if combined.contains("rent") && directionHint != .debit { return .rentalIncome }
        if combined.contains("loan") && directionHint == .credit { return .loanProceeds }
        if combined.contains("emi") || combined.contains("loan repay") { return .emiLoanPayment }
        if combined.contains("tds") { return .tdsDeduction }
        if combined.contains("sbint") || combined.contains("interest credit") || combined.contains("int pd") || (combined.contains("interest") && directionHint != .debit) {
            return .interestCredit
        }
        if combined.contains("redemption") || (combined.contains("invest") && directionHint == .credit) {
            return .investmentRedemption
        }
        if combined.contains("investment") || combined.contains("zerodha") || combined.contains("groww") || combined.contains("ibkr") || combined.contains("indmoney") || combined.contains("sip") {
            return directionHint == .credit ? .investmentRedemption : .investmentOutflow
        }
        if combined.contains("credit card") || combined.contains("cc bill") || combined.contains("card bill") {
            return .creditCardBillPayment
        }
        if combined.contains("bank transfer in") || (combined.contains("transfer") && directionHint == .credit && combined.contains("self")) {
            return .bankTransferIn
        }
        if combined.contains("bank transfer out") || (combined.contains("transfer") && directionHint == .debit && combined.contains("self")) {
            return .bankTransferOut
        }
        if combined.contains("insurance") || combined.contains("lic") || combined.contains("premium") {
            return .insurancePremium
        }
        if combined.contains("advance tax") || combined.contains("income tax") || combined.contains("gst") || combined.contains("tax payment") {
            return .taxPayment
        }
        if combined.contains("subscription") || combined.contains("auto-debit") || combined.contains("autopay") || combined.contains("netflix") || combined.contains("spotify") {
            return .subscriptionPayment
        }
        if combined.contains("bill") || combined.contains("utility") || combined.contains("electric") || combined.contains("broadband") || combined.contains("recharge") || combined.contains("bbps") {
            return .billUtilityPayment
        }
        if combined.contains("atm") || combined.contains("cash wdl") || combined.contains("cash withdrawal") {
            return .atmCashWithdrawal
        }
        if combined.contains("charge") || combined.contains("sms fee") || combined.contains("annual fee") || combined.contains("penalty") {
            return .bankCharges
        }
        if combined.contains("cash spend") { return .cashSpend }
        if combined.contains("upi") && directionHint != .credit { return .upiTransfer }
        if combined.contains("adjustment") { return .adjustment }

        if directionHint == .debit { return .withdrawal }
        if directionHint == .credit { return .deposit }
        return .deposit
    }

    // MARK: - Multi-Pass Duplicate Detection (DB + Within File)

    static func detectDuplicates(
        rows: [ParsedBankImportRow],
        existingTransactions: [BankTransaction]
    ) -> [ParsedBankImportRow] {
        var updated = rows
        let calendar = Calendar.current
        var usedDBTxIDs = Set<UUID>()
        let amtTolerance = Decimal(string: "0.50")!

        func effectiveNetAmount(for row: ParsedBankImportRow) -> Decimal {
            let gross = row.amount ?? .zero
            if row.transactionType == .interestCredit || row.transactionType == .fdInterestPayout {
                return max(.zero, gross - row.tdsAmount)
            }
            return gross
        }

        func amountMatches(_ row: ParsedBankImportRow, dbTx: BankTransaction) -> Bool {
            let gross = row.amount ?? .zero
            let net = effectiveNetAmount(for: row)
            let diff1 = abs(dbTx.amount - gross)
            let diff2 = abs(dbTx.amount - net)
            return diff1 <= amtTolerance || diff2 <= amtTolerance
        }

        func normalizedText(_ value: String?) -> String {
            (value ?? "")
                .lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
                .joined()
        }

        func normalizedRef(_ value: String?) -> String {
            (value ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
        }

        // PASS 1: Reference / UTR exact match (same side & matching amount within +/- 7 days)
        for i in 0..<updated.count {
            var row = updated[i]
            guard row.isValid, let rowDate = row.date else { continue }
            let ref = normalizedRef(row.referenceNumber)
            guard ref.count >= 4 else { continue }

            if let match = existingTransactions.first(where: { tx in
                guard !usedDBTxIDs.contains(tx.id) else { return false }
                guard tx.entrySide == row.entrySide else { return false }
                guard normalizedRef(tx.referenceNumber) == ref else { return false }
                let dayDiff = abs(calendar.dateComponents([.day], from: tx.transactionDate, to: rowDate).day ?? 999)
                return dayDiff <= 7 && amountMatches(row, dbTx: tx)
            }) {
                row.duplicateStatus = .referenceMatch(match)
                row.isSelected = false
                usedDBTxIDs.insert(match.id)
                updated[i] = row
            }
        }

        // PASS 2: 1-to-1 Exact Match (Same Calendar Day + Same Direction + Matching Amount)
        for i in 0..<updated.count {
            var row = updated[i]
            guard row.duplicateStatus == .none, row.isValid, let rowDate = row.date else { continue }

            if let exactMatch = existingTransactions.first(where: { tx in
                guard !usedDBTxIDs.contains(tx.id) else { return false }
                guard tx.entrySide == row.entrySide else { return false }
                guard calendar.isDate(tx.transactionDate, inSameDayAs: rowDate) else { return false }
                return amountMatches(row, dbTx: tx)
            }) {
                row.duplicateStatus = .exact(exactMatch)
                row.isSelected = false
                usedDBTxIDs.insert(exactMatch.id)
                updated[i] = row
            }
        }

        // PASS 3: Date-Shifted Match (+/- 2 days, same side, same amount, similar ref or description)
        for i in 0..<updated.count {
            var row = updated[i]
            guard row.duplicateStatus == .none, row.isValid, let rowDate = row.date else { continue }
            let rowDescNorm = normalizedText(row.descriptionText)
            let rowRef = normalizedRef(row.referenceNumber)

            if let shiftedMatch = existingTransactions.first(where: { tx in
                guard !usedDBTxIDs.contains(tx.id) else { return false }
                guard tx.entrySide == row.entrySide else { return false }
                let dayDiff = abs(calendar.dateComponents([.day], from: tx.transactionDate, to: rowDate).day ?? 999)
                guard dayDiff >= 1 && dayDiff <= 2 else { return false }
                guard amountMatches(row, dbTx: tx) else { return false }

                let dbRef = normalizedRef(tx.referenceNumber)
                if !rowRef.isEmpty && !dbRef.isEmpty && rowRef == dbRef {
                    return true
                }
                let dbDescNorm = normalizedText(tx.txDescription)
                if !rowDescNorm.isEmpty && !dbDescNorm.isEmpty &&
                    (rowDescNorm == dbDescNorm || rowDescNorm.contains(dbDescNorm) || dbDescNorm.contains(rowDescNorm)) {
                    return true
                }

                // Match FD/TD initial payment statement debits against auto-generated FD Creation debits
                let rowTextLower = "\(row.rawTypeString) \(row.descriptionText) \(row.notes ?? "")".lowercased()
                if tx.transactionType == .fdCreation &&
                    (row.transactionType == .fdCreation ||
                     rowTextLower.contains("fixed deposit") ||
                     rowTextLower.contains("term deposit") ||
                     rowTextLower.contains("td initial") ||
                     rowTextLower.contains("td payin")) {
                    return true
                }

                // Match inter-bank transfers across differing descriptions (e.g. "Transfer to own SBI account" vs "Transfer to SBI – Shopping")
                if row.transactionType.isTransfer && tx.transactionType.isTransfer {
                    let bankTokens = extractBankTokens(from: "\(row.descriptionText) \(row.notes ?? "")")
                    let dbBankTokens = extractBankTokens(from: "\(tx.txDescription) \(tx.notes ?? "")")
                    if !bankTokens.isDisjoint(with: dbBankTokens) {
                        return true
                    }
                }

                return false
            }) {
                row.duplicateStatus = .fuzzyDateShift(shiftedMatch, shiftedMatch.transactionDate)
                row.isSelected = false
                usedDBTxIDs.insert(shiftedMatch.id)
                updated[i] = row
            }
        }

        // PASS 4: Intra-File Duplicate Check (same date, side, amount, and same ref/description within this CSV/Excel)
        for i in 0..<updated.count {
            guard updated[i].duplicateStatus == .none,
                  updated[i].isValid,
                  let rowDate = updated[i].date else { continue }
            let refI = normalizedRef(updated[i].referenceNumber)
            let descI = normalizedText(updated[i].descriptionText)
            let amtI = effectiveNetAmount(for: updated[i])

            for j in 0..<i {
                guard updated[j].isValid,
                      let prevDate = updated[j].date,
                      updated[j].entrySide == updated[i].entrySide,
                      calendar.isDate(prevDate, inSameDayAs: rowDate) else { continue }
                let amtJ = effectiveNetAmount(for: updated[j])
                guard abs(amtI - amtJ) <= amtTolerance else { continue }

                let refJ = normalizedRef(updated[j].referenceNumber)
                let descJ = normalizedText(updated[j].descriptionText)
                let sameRef = !refI.isEmpty && !refJ.isEmpty && refI == refJ
                let sameDesc = !descI.isEmpty && descI == descJ
                if sameRef || sameDesc {
                    updated[i].duplicateStatus = .inFileDuplicate(updated[j].rowIndex)
                    updated[i].isSelected = false
                    break
                }
            }
        }

        return updated
    }

    /// Finds unlinked opposite-side transactions in a counterparty bank account that match
    /// an imported row by amount (±₹0.50) and date (±3 days) for optional linking instead of duplicating.
    static func findMatchingUnlinkedCounterpartyTransactions(
        for row: ParsedBankImportRow,
        in counterparty: BankAccount
    ) -> [BankTransaction] {
        guard let rowDate = row.date, let amt = row.amount, amt > .zero else { return [] }
        let isOut = (row.transactionType == .bankTransferOut || row.entrySide == .debit)
        return BankingService.matchingUnlinkedPeers(
            forDate: rowDate,
            amount: amt,
            isTransferOut: isOut,
            in: counterparty
        )
    }

    /// Infers the most likely counterparty `BankAccount` from transfer narration/notes when unambiguous.
    static func inferCounterpartyAccount(
        description: String,
        notes: String? = nil,
        currentAccountId: UUID?,
        otherAccounts: [BankAccount]
    ) -> BankAccount? {
        let candidates = otherAccounts.filter { $0.id != currentAccountId && $0.status != .archived }
        guard !candidates.isEmpty else { return nil }
        let haystack = "\(description) \(notes ?? "")".lowercased()
        guard !haystack.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        // 1. Account last-4 digits match (highest confidence)
        let digitMatches = candidates.filter { acc in
            guard let num = acc.accountNumber?.trimmingCharacters(in: .whitespacesAndNewlines),
                  num.count >= 4 else { return false }
            let suffix = String(num.suffix(4)).lowercased()
            return haystack.contains(suffix)
        }
        if digitMatches.count == 1 { return digitMatches.first }

        // 2. Nickname word/substring match
        let nicknameMatches = candidates.filter { acc in
            let nick = acc.nickname.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return nick.count >= 3 && haystack.contains(nick)
        }
        if nicknameMatches.count == 1 { return nicknameMatches.first }

        // 3. Bank name / common alias match
        let aliases: [String: [String]] = [
            "sbi": ["sbi", "state bank"],
            "tmb": ["tmb", "tamilnad mercantile"],
            "axis": ["axis", "axis bank"],
            "hdfc": ["hdfc", "hdfc bank"],
            "canara": ["canara", "canara bank"],
            "icici": ["icici", "icici bank"],
            "kotak": ["kotak"],
            "pnb": ["pnb", "punjab national"]
        ]
        let bankMatches = candidates.filter { acc in
            let bankLower = acc.bankName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !bankLower.isEmpty else { return false }
            if containsWord(bankLower, in: haystack) {
                return true
            }
            for (canonical, keys) in aliases where bankLower.contains(canonical) {
                if keys.contains(where: { containsWord($0, in: haystack) }) {
                    return true
                }
            }
            return false
        }
        if bankMatches.count == 1 { return bankMatches.first }

        return nil
    }

    private static func containsWord(_ token: String, in text: String) -> Bool {
        guard !token.isEmpty else { return false }
        let pattern = "\\b\(NSRegularExpression.escapedPattern(for: token))\\b"
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    private static func extractBankTokens(from text: String) -> Set<String> {
        let lower = text.lowercased()
        let known: [(canonical: String, terms: [String])] = [
            ("sbi", ["sbi", "state bank"]),
            ("axis", ["axis"]),
            ("hdfc", ["hdfc"]),
            ("canara", ["canara"]),
            ("tmb", ["tmb", "tamilnad mercantile"]),
            ("icici", ["icici"]),
            ("kotak", ["kotak"]),
            ("pnb", ["pnb", "punjab national"]),
            ("ippb", ["india post", "ippb"])
        ]
        var found = Set<String>()
        for item in known {
            if item.terms.contains(where: { containsWord($0, in: lower) }) {
                found.insert(item.canonical)
            }
        }
        return found
    }
}
