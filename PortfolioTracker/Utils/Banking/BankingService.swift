//
//  BankingService.swift
//  PortfolioTracker
//
//  Transactional & idempotent financial ledger operations for Bank Accounts,
//  Transfers, Fixed Deposits, Maturity Workflows, and Passive Interest Income.
//

import Foundation
import SwiftData

enum BankingError: LocalizedError {
    case invalidAmount(String)
    case sameAccountTransfer
    case duplicateOperation(String)
    case invalidFDState(String)
    case missingBankAccount
    
    var errorDescription: String? {
        switch self {
        case .invalidAmount(let msg): return msg
        case .sameAccountTransfer: return "Source and destination bank accounts must be different."
        case .duplicateOperation(let msg): return msg
        case .invalidFDState(let msg): return msg
        case .missingBankAccount: return "A linked bank account is required for this operation."
        }
    }
}

struct FDMaturityConfirmationSummary {
    let fixedDeposit: FixedDeposit
    let instructionType: FDMaturityInstructionType
    let executionDate: Date
    let isPremature: Bool
    let originalPrincipal: Decimal
    let totalInterestEarned: Decimal
    let unrecognizedInterestToLog: Decimal
    let tdsDeducted: Decimal
    let totalMaturityAmount: Decimal
    let amountCreditedToBank: Decimal
    let amountReinvested: Decimal
    let newFDPrincipal: Decimal?
    let newFDInterestRate: Decimal?
    let newFDTenureSummary: String?
    let newFDMaturityDate: Date?
}

@MainActor
final class BankingService {
    
    // MARK: - Institution & Bank Account CRUD
    
    @discardableResult
    static func findOrCreateInstitution(
        name: String,
        shortCode: String = "",
        in context: ModelContext
    ) throws -> BankInstitution {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var exactDesc = FetchDescriptor<BankInstitution>(predicate: #Predicate { $0.name == trimmed })
        exactDesc.fetchLimit = 1
        if let exact = (try? context.fetch(exactDesc))?.first {
            return exact
        }
        let existing = (try? context.fetch(FetchDescriptor<BankInstitution>())) ?? []
        if let found = existing.first(where: { $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }) {
            return found
        }
        let inst = BankInstitution(name: trimmed, shortCode: shortCode)
        context.insert(inst)
        try context.save()
        return inst
    }
    
    @discardableResult
    static func createBankAccount(
        bankName: String,
        nickname: String,
        category: Category? = nil,
        accountNumber: String? = nil,
        accountType: BankAccountType = .savings,
        ifsc: String? = nil,
        branch: String? = nil,
        accountHolder: String? = nil,
        openingBalance: Decimal = Decimal.zero,
        openingBalanceDate: Date = Date(),
        interestRate: Decimal = Decimal.zero,
        interestCalculationFrequency: InterestFrequency = .quarterly,
        interestCreditFrequency: InterestFrequency = .quarterly,
        notes: String? = nil,
        in context: ModelContext
    ) throws -> BankAccount {
        let cleanBank = bankName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNick = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanBank.isEmpty, !cleanNick.isEmpty else {
            throw BankingError.invalidAmount("Bank name and account nickname are required.")
        }
        
        let institution = try findOrCreateInstitution(name: cleanBank, in: context)
        let account = BankAccount(
            institution: institution,
            category: category,
            bankName: cleanBank,
            nickname: cleanNick,
            accountNumber: accountNumber,
            accountType: accountType,
            ifsc: ifsc,
            branch: branch,
            accountHolder: accountHolder,
            openingBalance: max(Decimal.zero, openingBalance),
            openingBalanceDate: openingBalanceDate,
            interestRate: max(Decimal.zero, interestRate),
            interestCalculationFrequency: interestCalculationFrequency,
            interestCreditFrequency: interestCreditFrequency,
            status: .active,
            notes: notes
        )
        context.insert(account)
        institution.accounts.append(account)
        if let cat = category {
            cat.bankAccounts.append(account)
        }
        
        if openingBalance > 0 {
            let openTx = BankTransaction(
                transactionDate: openingBalanceDate,
                transactionType: .openingBalance,
                entrySide: .credit,
                amount: openingBalance,
                account: account,
                txDescription: "Opening Balance – \(cleanNick)",
                notes: "Initial account opening balance",
                idempotencyKey: "opening-\(account.id.uuidString)"
            )
            context.insert(openTx)
            account.transactions.append(openTx)
        }
        
        try context.save()
        return account
    }
    
    static func updateBankAccount(
        _ account: BankAccount,
        bankName: String,
        nickname: String,
        category: Category? = nil,
        accountNumber: String?,
        accountType: BankAccountType,
        ifsc: String?,
        branch: String?,
        accountHolder: String?,
        interestRate: Decimal,
        interestCalculationFrequency: InterestFrequency,
        interestCreditFrequency: InterestFrequency,
        status: BankAccountStatus,
        notes: String?,
        in context: ModelContext
    ) throws {
        let cleanBank = bankName.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanBank.localizedCaseInsensitiveCompare(account.bankName) != .orderedSame && !cleanBank.isEmpty {
            let inst = try findOrCreateInstitution(name: cleanBank, in: context)
            account.institution = inst
        }
        account.category = category
        account.bankNameSnapshot = cleanBank
        account.nickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        account.accountNumber = accountNumber?.trimmingCharacters(in: .whitespacesAndNewlines)
        account.accountType = accountType
        account.ifsc = ifsc?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        account.branch = branch?.trimmingCharacters(in: .whitespacesAndNewlines)
        account.accountHolder = accountHolder?.trimmingCharacters(in: .whitespacesAndNewlines)
        account.interestRate = max(Decimal.zero, interestRate)
        account.interestCalculationFrequency = interestCalculationFrequency
        account.interestCreditFrequency = interestCreditFrequency
        account.status = status
        account.notes = notes
        account.updatedAt = Date()
        try context.save()
    }
    
    static func archiveBankAccount(_ account: BankAccount, in context: ModelContext) throws {
        account.status = .archived
        account.updatedAt = Date()
        try context.save()
    }
    
    // MARK: - Bank Transactions & Savings Interest
    
    @discardableResult
    static func recordBankTransaction(
        account: BankAccount,
        type: BankTransactionType,
        amount: Decimal,
        date: Date = Date(),
        description: String,
        referenceNumber: String? = nil,
        notes: String? = nil,
        entrySideOverride: LedgerEntrySide? = nil,
        expenseCategory: ExpenseCategory? = nil,
        linkAsExpense: Bool = false,
        expenseMerchant: String? = nil,
        idempotencyKey: String? = nil,
        in context: ModelContext
    ) throws -> BankTransaction {
        guard amount > 0 else {
            throw BankingError.invalidAmount("Transaction amount must be greater than zero.")
        }
        let side = entrySideOverride ?? type.defaultSide
        if linkAsExpense {
            guard type.canLinkAsExpense && side == .debit else {
                throw BankingError.invalidAmount("\(type.rawValue) cannot be marked as an expense.")
            }
        }
        if let key = idempotencyKey {
            var dupDesc = FetchDescriptor<BankTransaction>(predicate: #Predicate { $0.idempotencyKey == key })
            dupDesc.fetchLimit = 1
            if let dup = (try? context.fetch(dupDesc))?.first {
                return dup
            }
        }
        
        let finalDesc = description.isEmpty ? type.rawValue : description
        let tx = BankTransaction(
            transactionDate: date,
            transactionType: type,
            entrySide: side,
            amount: amount,
            account: account,
            referenceNumber: referenceNumber,
            txDescription: finalDesc,
            notes: notes,
            idempotencyKey: idempotencyKey
        )
        context.insert(tx)
        account.transactions.append(tx)
        
        if linkAsExpense {
            let source: ExpensePaymentSource = account.isCashInHand ? .cashInHand : .bankAccount
            let exp = ExpenseEntry(
                title: finalDesc,
                amount: amount,
                expenseDate: date,
                expenseCategory: expenseCategory,
                paymentSource: source,
                sourceLabelSnapshot: account.displayTitle,
                linkedBankAccountId: account.id,
                linkedBankTransactionId: tx.id,
                merchant: expenseMerchant,
                notes: notes
            )
            context.insert(exp)
            tx.linkedExpenseId = exp.id
        }
        
        account.updatedAt = Date()
        try context.save()
        return tx
    }
    
    static func updateBankTransaction(
        _ tx: BankTransaction,
        amount: Decimal,
        date: Date,
        description: String,
        referenceNumber: String?,
        notes: String?,
        transactionType: BankTransactionType? = nil,
        entrySide: LedgerEntrySide? = nil,
        tdsAmount: Decimal? = nil,
        in context: ModelContext
    ) throws {
        let effectiveType = transactionType ?? tx.transactionType
        if effectiveType == .fdRenewal {
            guard amount >= 0 else {
                throw BankingError.invalidAmount("Amount cannot be negative.")
            }
        } else {
            guard amount > 0 else {
                throw BankingError.invalidAmount("Transaction amount must be greater than zero.")
            }
        }
        
        let oldType = tx.transactionType
        let oldAmount = tx.amount
        let cleanDesc = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanRef = referenceNumber?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNotes = notes?.trimmingCharacters(in: .whitespacesAndNewlines)
        
        tx.transactionDate = date
        if let newType = transactionType, newType != tx.transactionType {
            tx.transactionType = newType
            if entrySide == nil && newType != .adjustment {
                tx.entrySide = newType.defaultSide
            }
        }
        tx.txDescription = cleanDesc.isEmpty ? tx.transactionType.rawValue : cleanDesc
        tx.referenceNumber = (cleanRef?.isEmpty == false) ? cleanRef : nil
        tx.notes = (cleanNotes?.isEmpty == false) ? cleanNotes : nil
        if let side = entrySide {
            tx.entrySide = side
        }
        
        // Sync linked PassiveIncomeEntry & FDInterestTransaction if this is an interest credit/payout
        let targetTxID = tx.id
        var incDesc = FetchDescriptor<PassiveIncomeEntry>(predicate: #Predicate { $0.linkedBankTransactionId == targetTxID })
        incDesc.fetchLimit = 1
        var linkedIncome = (try? context.fetch(incDesc))?.first
        var fdIntDesc = FetchDescriptor<FDInterestTransaction>(predicate: #Predicate { $0.linkedBankTransactionId == targetTxID })
        fdIntDesc.fetchLimit = 1
        let linkedFDInt = (try? context.fetch(fdIntDesc))?.first

        if linkedFDInt == nil {
            if tx.transactionType == .interestCredit && linkedIncome == nil,
               let acc = tx.account,
               !acc.isCashInHand && acc.accountType != .cash {
                let inc = PassiveIncomeEntry(
                    incomeType: .savingsInterest,
                    bankName: acc.bankName,
                    bankAccount: acc,
                    linkedBankTransactionId: tx.id,
                    grossAmount: amount,
                    tdsAmount: tdsAmount ?? Decimal.zero,
                    creditDate: date,
                    idempotencyKey: "bank-int-\(tx.id.uuidString)",
                    notes: tx.notes
                )
                context.insert(inc)
                acc.passiveIncomeEntries.append(inc)
                linkedIncome = inc
            } else if tx.transactionType != .interestCredit, let inc = linkedIncome {
                if let acc = inc.bankAccount {
                    acc.passiveIncomeEntries.removeAll { $0.id == inc.id }
                }
                context.delete(inc)
                linkedIncome = nil
            }
        }
        
        if linkedIncome != nil || linkedFDInt != nil {
            let gross = amount
            let safeTDS = max(Decimal.zero, min(tdsAmount ?? (linkedIncome?.tdsAmount ?? linkedFDInt?.tdsAmount ?? Decimal.zero), gross))
            let netCredit = max(Decimal.zero, gross - safeTDS).rounded(scale: 2)
            tx.amount = netCredit
            
            if let inc = linkedIncome {
                inc.grossAmount = gross
                inc.tdsAmount = safeTDS
                inc.netAmount = netCredit
                inc.creditDate = date
                inc.financialYear = BankingCalculator.indianFinancialYear(for: date)
                inc.notes = tx.notes
            }
            if let fdInt = linkedFDInt {
                let oldTDS = fdInt.tdsAmount
                fdInt.grossInterest = gross
                fdInt.tdsAmount = safeTDS
                fdInt.netInterest = netCredit
                fdInt.creditDate = date
                fdInt.financialYear = BankingCalculator.indianFinancialYear(for: date)
                fdInt.notes = tx.notes
                if let fd = fdInt.fixedDeposit {
                    fd.tdsDeductedTotal = max(Decimal.zero, fd.tdsDeductedTotal - oldTDS + safeTDS)
                    fd.updatedAt = Date()
                }
            }
        } else {
            tx.amount = amount.rounded(scale: 2)
        }
        
        // Sync Opening Balance metadata if editing Opening Balance transaction
        if tx.transactionType == .openingBalance, let acc = tx.account {
            acc.openingBalance = tx.amount
            acc.openingBalanceDate = date
        }
        
        // Sync paired transfer transaction if this is part of an inter-account transfer
        if let groupID = tx.transferGroupId {
            let peerDesc = FetchDescriptor<BankTransaction>(
                predicate: #Predicate { $0.transferGroupId == groupID && $0.id != targetTxID }
            )
            let peers = (try? context.fetch(peerDesc)) ?? []
            for peer in peers {
                peer.amount = tx.amount
                peer.transactionDate = date
                peer.referenceNumber = tx.referenceNumber
                peer.notes = tx.notes
                peer.auditLog = (peer.auditLog ?? "") + "\nSynced edit on \(Date().formatted(date: .abbreviated, time: .shortened))"
                peer.account?.updatedAt = Date()
            }
        }
        
        // Sync linked CreditCardTransaction if this was a Credit Card Bill Payment
        if let ccTxId = tx.linkedCreditCardTransactionId {
            let ccDesc = FetchDescriptor<CreditCardTransaction>(
                predicate: #Predicate { $0.id == ccTxId || $0.linkedBankTransactionId == targetTxID }
            )
            let matchingCCTxs = (try? context.fetch(ccDesc)) ?? []
            for ccTx in matchingCCTxs {
                ccTx.amount = tx.amount
                ccTx.transactionDate = date
                ccTx.referenceNumber = tx.referenceNumber
                ccTx.notes = tx.notes
                ccTx.creditCard?.updatedAt = Date()
            }
        }
        
        // Sync or unlink ExpenseEntry depending on updated type/side
        var expDesc: FetchDescriptor<ExpenseEntry>
        if let expId = tx.linkedExpenseId {
            expDesc = FetchDescriptor<ExpenseEntry>(predicate: #Predicate { $0.id == expId || $0.linkedBankTransactionId == targetTxID })
        } else {
            expDesc = FetchDescriptor<ExpenseEntry>(predicate: #Predicate { $0.linkedBankTransactionId == targetTxID })
        }
        expDesc.fetchLimit = 1
        if let linkedExp = (try? context.fetch(expDesc))?.first {
            if tx.transactionType.canLinkAsExpense && tx.entrySide == .debit {
                linkedExp.amount = tx.amount
                linkedExp.expenseDate = date
                linkedExp.title = tx.txDescription
                linkedExp.notes = tx.notes
            } else {
                context.delete(linkedExp)
                tx.linkedExpenseId = nil
            }
        }
        
        let stamp = Date().formatted(date: .abbreviated, time: .shortened)
        let typeChangeNote = oldType != tx.transactionType ? ", \(oldType.rawValue) → \(tx.transactionType.rawValue)" : ""
        tx.auditLog = (tx.auditLog ?? "") + "\nEdited on \(stamp) (prev \(oldAmount.formattedINR()) → \(tx.amount.formattedINR())\(typeChangeNote))"
        tx.account?.updatedAt = Date()
        try context.save()
    }
    
    static func deleteBankTransaction(_ tx: BankTransaction, in context: ModelContext) throws {
        let targetTxID = tx.id
        // 1. Delete paired transfer side if transferGroupId exists
        if let groupID = tx.transferGroupId {
            let peerDesc = FetchDescriptor<BankTransaction>(
                predicate: #Predicate { $0.transferGroupId == groupID && $0.id != targetTxID }
            )
            let peers = (try? context.fetch(peerDesc)) ?? []
            for peer in peers {
                if let peerAcc = peer.account {
                    peerAcc.transactions.removeAll { $0.id == peer.id }
                    peerAcc.updatedAt = Date()
                }
                context.delete(peer)
            }
        }
        
        // 2. Delete linked PassiveIncomeEntry records
        let incomeDesc = FetchDescriptor<PassiveIncomeEntry>(predicate: #Predicate { $0.linkedBankTransactionId == targetTxID })
        let linkedIncomeEntries = (try? context.fetch(incomeDesc)) ?? []
        for entry in linkedIncomeEntries {
            if let acc = entry.bankAccount {
                acc.passiveIncomeEntries.removeAll { $0.id == entry.id }
            }
            context.delete(entry)
        }
        
        // 3. Delete linked FDInterestTransaction records
        let fdIntDesc = FetchDescriptor<FDInterestTransaction>(predicate: #Predicate { $0.linkedBankTransactionId == targetTxID })
        let linkedFDInts = (try? context.fetch(fdIntDesc)) ?? []
        for fdInt in linkedFDInts {
            if let fd = fdInt.fixedDeposit {
                fd.tdsDeductedTotal = max(Decimal.zero, fd.tdsDeductedTotal - fdInt.tdsAmount)
                fd.interestTransactions.removeAll { $0.id == fdInt.id }
                fd.updatedAt = Date()
            }
            context.delete(fdInt)
        }
        
        // 4. Delete linked ExpenseEntry if present
        let expDesc: FetchDescriptor<ExpenseEntry>
        if let expId = tx.linkedExpenseId {
            expDesc = FetchDescriptor<ExpenseEntry>(predicate: #Predicate { $0.id == expId || $0.linkedBankTransactionId == targetTxID })
        } else {
            expDesc = FetchDescriptor<ExpenseEntry>(predicate: #Predicate { $0.linkedBankTransactionId == targetTxID })
        }
        let matchingExps = (try? context.fetch(expDesc)) ?? []
        for exp in matchingExps {
            context.delete(exp)
        }
        
        // 5. Delete paired CreditCardTransaction if this was a Credit Card Bill Payment
        if let ccTxId = tx.linkedCreditCardTransactionId {
            let ccDesc = FetchDescriptor<CreditCardTransaction>(
                predicate: #Predicate { $0.id == ccTxId || $0.linkedBankTransactionId == targetTxID }
            )
            let matchingCCTxs = (try? context.fetch(ccDesc)) ?? []
            for ccTx in matchingCCTxs {
                if let card = ccTx.creditCard {
                    card.transactions.removeAll { $0.id == ccTx.id }
                    card.updatedAt = Date()
                }
                context.delete(ccTx)
            }
        }
        
        // 6. Sync Opening Balance if deleting opening balance tx
        if let acc = tx.account {
            if tx.transactionType == .openingBalance {
                acc.openingBalance = Decimal.zero
            }
            acc.transactions.removeAll { $0.id == tx.id }
            acc.updatedAt = Date()
        }
        
        context.delete(tx)
        try context.save()
    }
    
    @discardableResult
    static func recordSavingsInterest(
        account: BankAccount,
        grossInterest: Decimal,
        tdsAmount: Decimal = Decimal.zero,
        creditDate: Date = Date(),
        incomeType: BankIncomeType = .savingsInterest,
        referenceNumber: String? = nil,
        notes: String? = nil,
        idempotencyKey: String? = nil,
        in context: ModelContext
    ) throws -> (transaction: BankTransaction, passiveIncome: PassiveIncomeEntry) {
        guard !(account.isCashInHand || account.accountType == .cash) else {
            throw BankingError.invalidAmount("Cash in Hand wallets cannot record bank passive interest.")
        }
        guard grossInterest > 0 else {
            throw BankingError.invalidAmount("Interest amount must be greater than zero.")
        }
        let safeTDS = max(Decimal.zero, min(tdsAmount, grossInterest))
        let netCredit = (grossInterest - safeTDS).rounded(scale: 2)
        
        if let key = idempotencyKey {
            var dupIncomeDesc = FetchDescriptor<PassiveIncomeEntry>(predicate: #Predicate { $0.idempotencyKey == key })
            dupIncomeDesc.fetchLimit = 1
            if ((try? context.fetch(dupIncomeDesc))?.isEmpty == false) {
                throw BankingError.duplicateOperation("This interest credit has already been recorded.")
            }
        }
        
        let tx = BankTransaction(
            transactionDate: creditDate,
            transactionType: .interestCredit,
            entrySide: .credit,
            amount: netCredit,
            account: account,
            referenceNumber: referenceNumber,
            txDescription: "\(incomeType.rawValue) – \(account.displayTitle)",
            notes: safeTDS > 0 ? "Gross: \(grossInterest.formattedINR()), TDS: \(safeTDS.formattedINR()). \(notes ?? "")" : notes,
            idempotencyKey: idempotencyKey
        )
        context.insert(tx)
        account.transactions.append(tx)
        
        let incomeEntry = PassiveIncomeEntry(
            incomeType: incomeType,
            bankName: account.bankName,
            bankAccount: account,
            linkedBankTransactionId: tx.id,
            grossAmount: grossInterest,
            tdsAmount: safeTDS,
            creditDate: creditDate,
            idempotencyKey: idempotencyKey ?? "bank-int-\(tx.id.uuidString)",
            notes: notes
        )
        context.insert(incomeEntry)
        account.passiveIncomeEntries.append(incomeEntry)
        account.updatedAt = Date()
        
        try context.save()
        return (tx, incomeEntry)
    }
    
    @discardableResult
    static func transferBetweenAccounts(
        from source: BankAccount,
        to destination: BankAccount,
        amount: Decimal,
        date: Date = Date(),
        referenceNumber: String? = nil,
        notes: String? = nil,
        in context: ModelContext
    ) throws -> (debit: BankTransaction, credit: BankTransaction) {
        guard source.id != destination.id else {
            throw BankingError.sameAccountTransfer
        }
        guard amount > 0 else {
            throw BankingError.invalidAmount("Transfer amount must be greater than zero.")
        }
        
        let groupID = UUID()
        let debitTx = BankTransaction(
            transactionDate: date,
            transactionType: .bankTransferOut,
            entrySide: .debit,
            amount: amount,
            account: source,
            counterpartyAccountId: destination.id,
            transferGroupId: groupID,
            referenceNumber: referenceNumber,
            txDescription: "Transfer to \(destination.displayTitle)",
            notes: notes
        )
        let creditTx = BankTransaction(
            transactionDate: date,
            transactionType: .bankTransferIn,
            entrySide: .credit,
            amount: amount,
            account: destination,
            counterpartyAccountId: source.id,
            transferGroupId: groupID,
            referenceNumber: referenceNumber,
            txDescription: "Transfer from \(source.displayTitle)",
            notes: notes
        )
        
        context.insert(debitTx)
        context.insert(creditTx)
        source.transactions.append(debitTx)
        destination.transactions.append(creditTx)
        source.updatedAt = Date()
        destination.updatedAt = Date()
        
        try context.save()
        return (debitTx, creditTx)
    }

    /// Updates an existing transfer's direction or counterparty bank, or converts a standalone
    /// bank transaction into a paired Inter-Bank Transfer (optionally linking an existing unlinked peer).
    static func applyTransferLinkage(
        for tx: BankTransaction,
        counterparty: BankAccount,
        isTransferOut: Bool,
        existingUnlinkedPeer: BankTransaction? = nil,
        in context: ModelContext
    ) throws {
        guard let currentAccount = tx.account else {
            throw BankingError.missingBankAccount
        }
        guard currentAccount.id != counterparty.id else {
            throw BankingError.sameAccountTransfer
        }

        let targetTxID = tx.id
        let newTxType: BankTransactionType = isTransferOut ? .bankTransferOut : .bankTransferIn
        let newSide: LedgerEntrySide = isTransferOut ? .debit : .credit
        let peerType: BankTransactionType = isTransferOut ? .bankTransferIn : .bankTransferOut
        let peerSide: LedgerEntrySide = isTransferOut ? .credit : .debit

        tx.transactionType = newTxType
        tx.entrySide = newSide
        tx.counterpartyAccountId = counterparty.id

        let isGenericDesc = tx.txDescription.isEmpty ||
            tx.txDescription.hasPrefix("Transfer to ") ||
            tx.txDescription.hasPrefix("Transfer from ") ||
            BankTransactionType.allCases.contains { $0.rawValue.caseInsensitiveCompare(tx.txDescription) == .orderedSame }
        if isGenericDesc {
            tx.txDescription = isTransferOut
                ? "Transfer to \(counterparty.displayTitle)"
                : "Transfer from \(counterparty.displayTitle)"
        }

        let stamp = Date().formatted(date: .abbreviated, time: .shortened)

        if let existingGroupID = tx.transferGroupId {
            let peerDesc = FetchDescriptor<BankTransaction>(
                predicate: #Predicate { $0.transferGroupId == existingGroupID && $0.id != targetTxID }
            )
            let peers = (try? context.fetch(peerDesc)) ?? []
            if let primaryPeer = peers.first {
                // Remove extra stale duplicates if any ever existed
                for extra in peers.dropFirst() {
                    if let acc = extra.account {
                        acc.transactions.removeAll { $0.id == extra.id }
                        acc.updatedAt = Date()
                    }
                    context.delete(extra)
                }

                if primaryPeer.account?.id != counterparty.id {
                    if let oldAcc = primaryPeer.account {
                        oldAcc.transactions.removeAll { $0.id == primaryPeer.id }
                        oldAcc.updatedAt = Date()
                    }
                    primaryPeer.account = counterparty
                    counterparty.transactions.append(primaryPeer)
                }

                primaryPeer.transactionType = peerType
                primaryPeer.entrySide = peerSide
                primaryPeer.amount = tx.amount
                primaryPeer.transactionDate = tx.transactionDate
                primaryPeer.counterpartyAccountId = currentAccount.id
                primaryPeer.referenceNumber = tx.referenceNumber
                primaryPeer.notes = tx.notes
                let peerGeneric = primaryPeer.txDescription.isEmpty ||
                    primaryPeer.txDescription.hasPrefix("Transfer to ") ||
                    primaryPeer.txDescription.hasPrefix("Transfer from ")
                if peerGeneric {
                    primaryPeer.txDescription = isTransferOut
                        ? "Transfer from \(currentAccount.displayTitle)"
                        : "Transfer to \(currentAccount.displayTitle)"
                }
                primaryPeer.auditLog = (primaryPeer.auditLog ?? "") + "\nSynced transfer update on \(stamp)"
            } else {
                let createdPeer = BankTransaction(
                    transactionDate: tx.transactionDate,
                    transactionType: peerType,
                    entrySide: peerSide,
                    amount: tx.amount,
                    account: counterparty,
                    counterpartyAccountId: currentAccount.id,
                    transferGroupId: existingGroupID,
                    referenceNumber: tx.referenceNumber,
                    txDescription: isTransferOut
                        ? "Transfer from \(currentAccount.displayTitle)"
                        : "Transfer to \(currentAccount.displayTitle)",
                    notes: tx.notes
                )
                context.insert(createdPeer)
                counterparty.transactions.append(createdPeer)
            }
        } else {
            let groupID = UUID()
            tx.transferGroupId = groupID

            if let matchPeer = existingUnlinkedPeer,
               matchPeer.transferGroupId == nil,
               matchPeer.account?.id == counterparty.id,
               matchPeer.id != tx.id {
                matchPeer.transferGroupId = groupID
                matchPeer.counterpartyAccountId = currentAccount.id
                matchPeer.transactionType = peerType
                matchPeer.entrySide = peerSide
                matchPeer.amount = tx.amount
                matchPeer.transactionDate = tx.transactionDate
                if matchPeer.referenceNumber == nil {
                    matchPeer.referenceNumber = tx.referenceNumber
                }
                matchPeer.auditLog = (matchPeer.auditLog ?? "") + "\nPaired as transfer on \(stamp)"
            } else {
                let createdPeer = BankTransaction(
                    transactionDate: tx.transactionDate,
                    transactionType: peerType,
                    entrySide: peerSide,
                    amount: tx.amount,
                    account: counterparty,
                    counterpartyAccountId: currentAccount.id,
                    transferGroupId: groupID,
                    referenceNumber: tx.referenceNumber,
                    txDescription: isTransferOut
                        ? "Transfer from \(currentAccount.displayTitle)"
                        : "Transfer to \(currentAccount.displayTitle)",
                    notes: tx.notes
                )
                context.insert(createdPeer)
                counterparty.transactions.append(createdPeer)
            }
        }

        currentAccount.updatedAt = Date()
        counterparty.updatedAt = Date()
        try context.save()
    }

    /// Removes the inter-bank transfer pairing from `tx`, either deleting the counterparty's
    /// entry or leaving it behind as a standalone Deposit/Withdrawal.
    static func unlinkTransferRelationship(
        for tx: BankTransaction,
        deleteCounterpartyEntry: Bool,
        in context: ModelContext
    ) throws {
        guard let groupID = tx.transferGroupId else { return }
        let targetTxID = tx.id
        let stamp = Date().formatted(date: .abbreviated, time: .shortened)

        let peerDesc = FetchDescriptor<BankTransaction>(
            predicate: #Predicate { $0.transferGroupId == groupID && $0.id != targetTxID }
        )
        let peers = (try? context.fetch(peerDesc)) ?? []
        for peer in peers {
            if deleteCounterpartyEntry {
                if let peerAcc = peer.account {
                    peerAcc.transactions.removeAll { $0.id == peer.id }
                    peerAcc.updatedAt = Date()
                }
                context.delete(peer)
            } else {
                peer.transferGroupId = nil
                peer.counterpartyAccountId = nil
                if peer.transactionType.isTransfer {
                    peer.transactionType = (peer.entrySide == .credit) ? .deposit : .withdrawal
                }
                peer.auditLog = (peer.auditLog ?? "") + "\nUnlinked from transfer on \(stamp)"
                peer.account?.updatedAt = Date()
            }
        }

        tx.transferGroupId = nil
        tx.counterpartyAccountId = nil
        tx.account?.updatedAt = Date()
        try context.save()
    }

    /// Finds unlinked opposite-side transactions in `counterparty` within ±3 days and ±₹0.50
    /// so an edited transaction can optionally pair with an existing entry rather than creating a duplicate.
    static func matchingUnlinkedPeers(
        forDate date: Date,
        amount: Decimal,
        isTransferOut: Bool,
        in counterparty: BankAccount
    ) -> [BankTransaction] {
        guard amount > .zero else { return [] }
        let expectedPeerSide: LedgerEntrySide = isTransferOut ? .credit : .debit
        let tolerance = Decimal(string: "0.50")!
        let calendar = Calendar.current

        return counterparty.transactions
            .filter { candidate in
                guard candidate.transferGroupId == nil else { return false }
                guard candidate.entrySide == expectedPeerSide else { return false }
                guard abs(candidate.amount - amount) <= tolerance else { return false }
                let diff = abs(calendar.dateComponents([.day], from: candidate.transactionDate, to: date).day ?? 999)
                return diff <= 3
            }
            .sorted { a, b in
                let dA = abs(a.transactionDate.timeIntervalSince(date))
                let dB = abs(b.transactionDate.timeIntervalSince(date))
                if dA != dB { return dA < dB }
                return a.createdAt > b.createdAt
            }
    }

    /// Finds unlinked debit transactions on `account` around `date` (±`toleranceDays`) matching `amount` (±₹0.50)
    /// that may already represent the bank outflow for a newly created Fixed/Recurring Deposit.
    static func matchingUnlinkedFDCreationDebits(
        forAccount account: BankAccount,
        amount: Decimal,
        aroundDate date: Date,
        toleranceDays: Int = 5
    ) -> [BankTransaction] {
        guard amount > .zero else { return [] }
        let tolerance = Decimal(string: "0.50")!
        let calendar = Calendar.current
        let fdKeywords = ["fixed deposit", "term deposit", "td initial", "td payin", "fd creation", "open fd", "recurring deposit"]

        return account.transactions
            .filter { tx in
                guard tx.entrySide == .debit else { return false }
                guard tx.linkedFDId == nil else { return false }
                guard tx.transactionType != .openingBalance && tx.transactionType != .fdClosure else { return false }
                guard abs(tx.amount - amount) <= tolerance else { return false }
                let diff = abs(calendar.dateComponents([.day], from: tx.transactionDate, to: date).day ?? 999)
                guard diff <= toleranceDays else { return false }

                let text = "\(tx.txDescription) \(tx.notes ?? "")".lowercased()
                let hasKeyword = tx.transactionType == .fdCreation || fdKeywords.contains { text.contains($0) }
                return hasKeyword || tx.transactionType == .investmentOutflow
            }
            .sorted { a, b in
                let aText = "\(a.txDescription) \(a.notes ?? "")".lowercased()
                let bText = "\(b.txDescription) \(b.notes ?? "")".lowercased()
                let aKey = fdKeywords.contains { aText.contains($0) }
                let bKey = fdKeywords.contains { bText.contains($0) }
                if aKey != bKey { return aKey }
                return abs(a.transactionDate.timeIntervalSince(date)) < abs(b.transactionDate.timeIntervalSince(date))
            }
    }

    /// Removes the auto-generated `FD Creation` bank debit linked to `fd` (for instance, when the bank outflow
    /// was already imported from a bank statement) without deleting the Fixed Deposit itself.
    @discardableResult
    static func removeFDCreationBankDebit(
        for fd: FixedDeposit,
        in context: ModelContext
    ) throws -> Int {
        guard let account = fd.bankAccount else {
            fd.deductFromBankBalance = false
            fd.updatedAt = Date()
            try context.save()
            return 0
        }

        let targetFDID = fd.id
        let expectedKey = "fd-create-\(targetFDID.uuidString)"
        let matchingTxs = account.transactions.filter { tx in
            tx.transactionType == .fdCreation &&
            (tx.linkedFDId == targetFDID || tx.idempotencyKey == expectedKey)
        }

        for tx in matchingTxs {
            account.transactions.removeAll { $0.id == tx.id }
            context.delete(tx)
        }

        fd.deductFromBankBalance = false
        fd.updatedAt = Date()
        account.updatedAt = Date()
        try context.save()
        return matchingTxs.count
    }
    
    // MARK: - Fixed Deposit Creation & Periodic Payouts
    
    @discardableResult
    static func createFixedDeposit(
        bankAccount: BankAccount,
        fdName: String = "",
        fdNumber: String? = nil,
        depositKind: DepositKind = .fixedDeposit,
        monthlyInstallment: Decimal? = nil,
        totalInstallmentsCount: Int? = nil,
        installmentsPaidCount: Int? = nil,
        principalAmount: Decimal,
        bookingDate: Date = Date(),
        tenureYears: Int = 1,
        tenureMonths: Int = 0,
        tenureDays: Int = 0,
        maturityDateOverride: Date? = nil,
        interestRate: Decimal,
        interestType: FDInterestType = .cumulative,
        compoundingFrequency: InterestFrequency = .quarterly,
        payoutFrequency: FDPayoutFrequency = .atMaturity,
        calculationConvention: FDCalculationConvention = .indianQuarterly,
        bankConfirmedMaturityAmount: Decimal? = nil,
        nominee: String? = nil,
        notes: String? = nil,
        deductFromBankBalance: Bool = true,
        parentFDId: UUID? = nil,
        in context: ModelContext
    ) throws -> FixedDeposit {
        let effectivePrincipal: Decimal
        if depositKind == .recurringDeposit {
            let inst = monthlyInstallment ?? principalAmount
            let paid = max(1, installmentsPaidCount ?? 1)
            guard inst > 0 else {
                throw BankingError.invalidAmount("RD monthly installment must be greater than zero.")
            }
            effectivePrincipal = (inst * Decimal(paid)).rounded(scale: 2)
        } else {
            guard principalAmount > 0 else {
                throw BankingError.invalidAmount("FD principal amount must be greater than zero.")
            }
            effectivePrincipal = principalAmount
        }
        
        let fd = FixedDeposit(
            fdName: fdName,
            fdNumber: fdNumber,
            depositKind: depositKind,
            monthlyInstallment: depositKind == .recurringDeposit ? (monthlyInstallment ?? principalAmount) : nil,
            totalInstallmentsCount: depositKind == .recurringDeposit ? (totalInstallmentsCount ?? max(1, tenureYears * 12 + tenureMonths)) : nil,
            installmentsPaidCount: depositKind == .recurringDeposit ? max(1, installmentsPaidCount ?? 1) : nil,
            bankAccount: bankAccount,
            principalAmount: effectivePrincipal,
            bookingDate: bookingDate,
            tenureYears: tenureYears,
            tenureMonths: tenureMonths,
            tenureDays: tenureDays,
            maturityDate: maturityDateOverride,
            interestRate: max(Decimal.zero, interestRate),
            interestType: interestType,
            compoundingFrequency: compoundingFrequency,
            payoutFrequency: payoutFrequency,
            calculationConvention: calculationConvention,
            bankConfirmedMaturityAmount: bankConfirmedMaturityAmount,
            nominee: nominee,
            notes: notes,
            status: .active,
            parentFDId: parentFDId,
            deductFromBankBalance: deductFromBankBalance
        )
        context.insert(fd)
        bankAccount.fixedDeposits.append(fd)
        
        if deductFromBankBalance {
            let debitAmount = (depositKind == .recurringDeposit) ? (fd.monthlyInstallment ?? effectivePrincipal) : effectivePrincipal
            let label = depositKind == .recurringDeposit ? "RD Installment #1 Created" : "FD Created"
            let debitTx = BankTransaction(
                transactionDate: bookingDate,
                transactionType: .fdCreation,
                entrySide: .debit,
                amount: debitAmount,
                account: bankAccount,
                linkedFDId: fd.id,
                linkedFDNameSnapshot: fd.displayName,
                referenceNumber: fdNumber,
                txDescription: "\(label) – \(fd.displayName)",
                notes: "Principal locked at \(interestRate)% p.a. until \(fd.maturityDate.formatted(date: .abbreviated, time: .omitted))",
                idempotencyKey: "fd-create-\(fd.id.uuidString)"
            )
            context.insert(debitTx)
            bankAccount.transactions.append(debitTx)
        }
        
        bankAccount.updatedAt = Date()
        try context.save()
        return fd
    }
    
    @discardableResult
    static func recordRDInstallment(
        rd: FixedDeposit,
        amount: Decimal? = nil,
        date: Date = Date(),
        debitFromBankBalance: Bool = true,
        in context: ModelContext
    ) throws -> BankTransaction? {
        guard rd.isRecurringDeposit, rd.status.isOpen else {
            throw BankingError.invalidFDState("Installments can only be added to an open Recurring Deposit.")
        }
        let instAmt = amount ?? rd.monthlyInstallment ?? Decimal.zero
        guard instAmt > 0 else {
            throw BankingError.invalidAmount("RD installment amount must be greater than zero.")
        }
        let nextNum = (rd.installmentsPaidCount ?? 0) + 1
        rd.installmentsPaidCount = nextNum
        rd.principalAmount = (rd.principalAmount + instAmt).rounded(scale: 2)
        rd.updatedAt = Date()
        
        var bankTx: BankTransaction? = nil
        if debitFromBankBalance, let account = rd.bankAccount {
            let tx = BankTransaction(
                transactionDate: date,
                transactionType: .fdCreation,
                entrySide: .debit,
                amount: instAmt,
                account: account,
                linkedFDId: rd.id,
                linkedFDNameSnapshot: rd.displayName,
                referenceNumber: rd.fdNumber,
                txDescription: "RD Installment #\(nextNum) – \(rd.displayName)",
                notes: "Recurring deposit monthly installment",
                idempotencyKey: "rd-inst-\(rd.id.uuidString)-\(nextNum)"
            )
            context.insert(tx)
            account.transactions.append(tx)
            account.updatedAt = Date()
            bankTx = tx
        }
        
        try context.save()
        return bankTx
    }
    
    @discardableResult
    static func recordFDInterestPayout(
        fd: FixedDeposit,
        grossInterest: Decimal,
        tdsAmount: Decimal = Decimal.zero,
        creditDate: Date = Date(),
        creditToBankAccount: Bool = true,
        schedulePeriodKey: String? = nil,
        isAutoGenerated: Bool = false,
        notes: String? = nil,
        in context: ModelContext
    ) throws -> (fdInterest: FDInterestTransaction, bankTransaction: BankTransaction?, passiveIncome: PassiveIncomeEntry) {
        guard grossInterest > 0 else {
            throw BankingError.invalidAmount("FD interest amount must be greater than zero.")
        }
        
        // Duplicate prevention on scheduled period key
        if let key = schedulePeriodKey,
           fd.interestTransactions.contains(where: { $0.schedulePeriodKey == key }) {
            throw BankingError.duplicateOperation("Interest for period \(key) has already been recorded for this FD.")
        }
        
        // Prevent accidental duplicate manual credit on same date & amount
        let cal = Calendar.current
        if fd.interestTransactions.contains(where: {
            cal.isDate($0.creditDate, inSameDayAs: creditDate) &&
            abs($0.grossInterest - grossInterest) < Decimal(string: "0.01")! &&
            $0.interestKind == (creditToBankAccount ? .periodicPayout : .cumulativeAccrual)
        }) {
            throw BankingError.duplicateOperation("A matching FD interest entry on \(creditDate.formatted(date: .abbreviated, time: .omitted)) already exists.")
        }
        
        let safeTDS = max(Decimal.zero, min(tdsAmount, grossInterest))
        let netInterest = (grossInterest - safeTDS).rounded(scale: 2)
        
        var bankTx: BankTransaction? = nil
        if creditToBankAccount, let account = fd.bankAccount, netInterest > 0 {
            let tx = BankTransaction(
                transactionDate: creditDate,
                transactionType: .fdInterestPayout,
                entrySide: .credit,
                amount: netInterest,
                account: account,
                linkedFDId: fd.id,
                linkedFDNameSnapshot: fd.displayName,
                referenceNumber: fd.fdNumber,
                txDescription: "FD Interest Payout – \(fd.displayName)",
                notes: safeTDS > 0 ? "Gross: \(grossInterest.formattedINR()), TDS: \(safeTDS.formattedINR()). \(notes ?? "")" : notes,
                idempotencyKey: schedulePeriodKey.map { "fd-int-\(fd.id.uuidString)-\($0)" }
            )
            context.insert(tx)
            account.transactions.append(tx)
            bankTx = tx
        }
        
        let fdInt = FDInterestTransaction(
            fixedDeposit: fd,
            creditDate: creditDate,
            grossInterest: grossInterest,
            tdsAmount: safeTDS,
            interestKind: creditToBankAccount ? .periodicPayout : .cumulativeAccrual,
            creditedToBankAccount: creditToBankAccount,
            linkedBankTransactionId: bankTx?.id,
            schedulePeriodKey: schedulePeriodKey,
            isAutoGenerated: isAutoGenerated,
            notes: notes
        )
        context.insert(fdInt)
        fd.interestTransactions.append(fdInt)
        fd.tdsDeductedTotal += safeTDS
        fd.updatedAt = Date()
        
        let incomeType: BankIncomeType = {
            switch fd.payoutFrequency {
            case .monthly: return .monthlyFDInterest
            case .quarterly: return .quarterlyFDInterest
            case .halfYearly: return .halfYearlyFDInterest
            default: return .fdInterest
            }
        }()
        
        let passive = PassiveIncomeEntry(
            incomeType: incomeType,
            bankName: fd.bankAccount?.bankName ?? "Bank",
            bankAccount: fd.bankAccount,
            linkedFDId: fd.id,
            linkedFDNameSnapshot: fd.displayName,
            linkedBankTransactionId: bankTx?.id,
            linkedFDInterestId: fdInt.id,
            grossAmount: grossInterest,
            tdsAmount: safeTDS,
            creditDate: creditDate,
            idempotencyKey: schedulePeriodKey.map { "pi-fd-\(fd.id.uuidString)-\($0)" } ?? "pi-fd-\(fdInt.id.uuidString)",
            notes: notes
        )
        context.insert(passive)
        fd.bankAccount?.passiveIncomeEntries.append(passive)
        
        try context.save()
        return (fdInt, bankTx, passive)
    }
    
    // MARK: - FD Maturity, Closure & Renewal Confirmation & Execution
    
    static func buildMaturityConfirmationSummary(
        fd: FixedDeposit,
        instructionType: FDMaturityInstructionType,
        executionDate: Date,
        isPremature: Bool,
        penaltyRatePercent: Decimal,
        tdsAmount: Decimal,
        manualMaturityOverride: Decimal?,
        newRate: Decimal?,
        newTenureYears: Int?,
        newTenureMonths: Int?,
        newTenureDays: Int?
    ) -> FDMaturityConfirmationSummary {
        let quote = BankingCalculator.maturityQuote(
            for: fd,
            asOf: executionDate,
            isPremature: isPremature,
            penaltyRatePercent: penaltyRatePercent,
            tdsAmount: tdsAmount,
            manualMaturityAmountOverride: manualMaturityOverride
        )
        
        switch instructionType {
        case .closeFD:
            return FDMaturityConfirmationSummary(
                fixedDeposit: fd,
                instructionType: .closeFD,
                executionDate: executionDate,
                isPremature: isPremature,
                originalPrincipal: quote.principalAmount,
                totalInterestEarned: quote.grossInterestEarned,
                unrecognizedInterestToLog: quote.unrecognizedGrossInterest,
                tdsDeducted: quote.tdsAmount,
                totalMaturityAmount: quote.totalNetPayoutIfClosed,
                amountCreditedToBank: quote.totalNetPayoutIfClosed,
                amountReinvested: Decimal.zero,
                newFDPrincipal: nil,
                newFDInterestRate: nil,
                newFDTenureSummary: nil,
                newFDMaturityDate: nil
            )
            
        case .renewPrincipalOnly:
            let newP = quote.principalAmount
            let r = newRate ?? fd.interestRate
            let y = newTenureYears ?? fd.tenureYears
            let m = newTenureMonths ?? fd.tenureMonths
            let d = newTenureDays ?? fd.tenureDays
            let newMat = BankingCalculator.calculateMaturityDate(bookingDate: executionDate, years: y, months: m, days: d)
            let tenureDesc = formatTenure(years: y, months: m, days: d)
            return FDMaturityConfirmationSummary(
                fixedDeposit: fd,
                instructionType: .renewPrincipalOnly,
                executionDate: executionDate,
                isPremature: isPremature,
                originalPrincipal: quote.principalAmount,
                totalInterestEarned: quote.grossInterestEarned,
                unrecognizedInterestToLog: quote.unrecognizedGrossInterest,
                tdsDeducted: quote.tdsAmount,
                totalMaturityAmount: quote.totalNetPayoutIfClosed,
                amountCreditedToBank: quote.netUnpaidInterest,
                amountReinvested: newP,
                newFDPrincipal: newP,
                newFDInterestRate: r,
                newFDTenureSummary: tenureDesc,
                newFDMaturityDate: newMat
            )
            
        case .renewPrincipalAndInterest:
            let newP = quote.totalNetPayoutIfClosed
            let r = newRate ?? fd.interestRate
            let y = newTenureYears ?? fd.tenureYears
            let m = newTenureMonths ?? fd.tenureMonths
            let d = newTenureDays ?? fd.tenureDays
            let newMat = BankingCalculator.calculateMaturityDate(bookingDate: executionDate, years: y, months: m, days: d)
            let tenureDesc = formatTenure(years: y, months: m, days: d)
            return FDMaturityConfirmationSummary(
                fixedDeposit: fd,
                instructionType: .renewPrincipalAndInterest,
                executionDate: executionDate,
                isPremature: isPremature,
                originalPrincipal: quote.principalAmount,
                totalInterestEarned: quote.grossInterestEarned,
                unrecognizedInterestToLog: quote.unrecognizedGrossInterest,
                tdsDeducted: quote.tdsAmount,
                totalMaturityAmount: quote.totalNetPayoutIfClosed,
                amountCreditedToBank: Decimal.zero,
                amountReinvested: newP,
                newFDPrincipal: newP,
                newFDInterestRate: r,
                newFDTenureSummary: tenureDesc,
                newFDMaturityDate: newMat
            )
            
        case .manualDecision:
            return FDMaturityConfirmationSummary(
                fixedDeposit: fd,
                instructionType: .manualDecision,
                executionDate: executionDate,
                isPremature: isPremature,
                originalPrincipal: quote.principalAmount,
                totalInterestEarned: quote.grossInterestEarned,
                unrecognizedInterestToLog: Decimal.zero,
                tdsDeducted: Decimal.zero,
                totalMaturityAmount: quote.totalNetPayoutIfClosed,
                amountCreditedToBank: Decimal.zero,
                amountReinvested: Decimal.zero,
                newFDPrincipal: nil,
                newFDInterestRate: nil,
                newFDTenureSummary: nil,
                newFDMaturityDate: nil
            )
        }
    }
    
    @discardableResult
    static func executeFDMaturityInstruction(
        fd: FixedDeposit,
        instructionType: FDMaturityInstructionType,
        executionDate: Date = Date(),
        isPremature: Bool = false,
        penaltyRatePercent: Decimal = Decimal.zero,
        tdsAmount: Decimal = Decimal.zero,
        manualMaturityOverride: Decimal? = nil,
        newFDName: String? = nil,
        newRate: Decimal? = nil,
        newTenureYears: Int? = nil,
        newTenureMonths: Int? = nil,
        newTenureDays: Int? = nil,
        newInterestType: FDInterestType? = nil,
        newCompounding: InterestFrequency? = nil,
        newPayoutFrequency: FDPayoutFrequency? = nil,
        newConvention: FDCalculationConvention? = nil,
        notes: String? = nil,
        in context: ModelContext
    ) throws -> (instruction: FDMaturityInstruction, newFD: FixedDeposit?) {
        guard fd.status.isOpen else {
            throw BankingError.invalidFDState("This Fixed Deposit is already \(fd.status.rawValue). Duplicate closure/renewal blocked.")
        }
        
        if instructionType == .manualDecision {
            fd.status = .awaitingInstructions
            fd.updatedAt = Date()
            let deferred = FDMaturityInstruction(
                fixedDeposit: fd,
                instructionType: .manualDecision,
                executionStatus: .deferred,
                executionDate: nil,
                principalAmount: fd.principalAmount,
                interestAmount: fd.accruedInterestToDate(asOf: executionDate),
                tdsAmount: Decimal.zero,
                totalMaturityAmount: fd.currentValuation(asOf: executionDate),
                amountCreditedToBank: Decimal.zero,
                amountReinvested: Decimal.zero,
                isPremature: false,
                idempotencyKey: "defer-\(fd.id.uuidString)-\(Int(executionDate.timeIntervalSince1970))",
                notes: notes ?? "Deferred for manual decision"
            )
            context.insert(deferred)
            fd.maturityInstructions.append(deferred)
            try context.save()
            return (deferred, nil)
        }
        
        let execIdempotencyKey = "maturity-exec-\(fd.id.uuidString)"
        var instrDesc = FetchDescriptor<FDMaturityInstruction>(
            predicate: #Predicate { $0.idempotencyKey == execIdempotencyKey && $0.executionStatusRaw == "Executed" }
        )
        instrDesc.fetchLimit = 1
        if ((try? context.fetch(instrDesc))?.isEmpty == false) {
            throw BankingError.duplicateOperation("Maturity execution already completed for \(fd.displayName).")
        }
        
        guard let account = fd.bankAccount else {
            throw BankingError.missingBankAccount
        }
        
        let quote = BankingCalculator.maturityQuote(
            for: fd,
            asOf: executionDate,
            isPremature: isPremature,
            penaltyRatePercent: penaltyRatePercent,
            tdsAmount: tdsAmount,
            manualMaturityAmountOverride: manualMaturityOverride
        )
        
        let rootID = findRootFDId(for: fd, in: context)
        
        // Record unrecognized interest in FDInterestTransaction & PassiveIncomeEntry ONCE (never double counting!)
        let unrecognizedGross = quote.unrecognizedGrossInterest
        let tdsOnFinal = quote.tdsAmount
        let netUnrecognized = max(Decimal.zero, unrecognizedGross - tdsOnFinal).rounded(scale: 2)
        let netInterestToBank = quote.netUnpaidInterest
        
        var interestBankTxId: UUID? = nil
        
        switch instructionType {
        case .closeFD:
            // 1. Credit principal back to bank account (movement, NOT income)
            let principalTx = BankTransaction(
                transactionDate: executionDate,
                transactionType: .fdClosure,
                entrySide: .credit,
                amount: quote.principalAmount,
                account: account,
                linkedFDId: fd.id,
                linkedFDNameSnapshot: fd.displayName,
                referenceNumber: fd.fdNumber,
                txDescription: "FD Principal Return – \(fd.displayName)",
                notes: isPremature ? "Premature closure principal return" : "Maturity principal return",
                idempotencyKey: "fd-close-prin-\(fd.id.uuidString)"
            )
            context.insert(principalTx)
            account.transactions.append(principalTx)
            
            // 2. Credit unpaid net interest to bank account (if > 0)
            if netInterestToBank > 0 {
                let intTx = BankTransaction(
                    transactionDate: executionDate,
                    transactionType: .fdInterestPayout,
                    entrySide: .credit,
                    amount: netInterestToBank,
                    account: account,
                    linkedFDId: fd.id,
                    linkedFDNameSnapshot: fd.displayName,
                    referenceNumber: fd.fdNumber,
                    txDescription: "FD Maturity Interest – \(fd.displayName)",
                    notes: tdsOnFinal > 0 ? "Gross: \(quote.netUnpaidInterest + tdsOnFinal), TDS: \(tdsOnFinal)" : notes,
                    idempotencyKey: "fd-close-int-\(fd.id.uuidString)"
                )
                context.insert(intTx)
                account.transactions.append(intTx)
                interestBankTxId = intTx.id
            }
            
            if unrecognizedGross > 0 {
                let fdInt = FDInterestTransaction(
                    fixedDeposit: fd,
                    creditDate: executionDate,
                    grossInterest: unrecognizedGross,
                    tdsAmount: tdsOnFinal,
                    interestKind: isPremature ? .prematureClosureInterest : .maturityInterest,
                    creditedToBankAccount: true,
                    linkedBankTransactionId: interestBankTxId,
                    schedulePeriodKey: "maturity-\(fd.id.uuidString)",
                    notes: notes
                )
                context.insert(fdInt)
                fd.interestTransactions.append(fdInt)
                
                let passive = PassiveIncomeEntry(
                    incomeType: .maturityInterest,
                    bankName: account.bankName,
                    bankAccount: account,
                    linkedFDId: fd.id,
                    linkedFDNameSnapshot: fd.displayName,
                    linkedBankTransactionId: interestBankTxId,
                    linkedFDInterestId: fdInt.id,
                    grossAmount: unrecognizedGross,
                    tdsAmount: tdsOnFinal,
                    creditDate: executionDate,
                    idempotencyKey: "pi-fd-mat-\(fd.id.uuidString)",
                    notes: notes
                )
                context.insert(passive)
                account.passiveIncomeEntries.append(passive)
            }
            
            fd.status = isPremature ? .prematurelyClosed : .closed
            fd.actualMaturityAmount = quote.totalNetPayoutIfClosed
            fd.actualInterestEarned = quote.grossInterestEarned
            fd.prematurePenaltyRate = isPremature ? penaltyRatePercent : nil
            fd.tdsDeductedTotal += tdsOnFinal
            fd.closedAt = executionDate
            fd.updatedAt = Date()
            
            let instruction = FDMaturityInstruction(
                fixedDeposit: fd,
                instructionType: .closeFD,
                executionStatus: .executed,
                executionDate: executionDate,
                principalAmount: quote.principalAmount,
                interestAmount: quote.grossInterestEarned,
                tdsAmount: tdsOnFinal,
                totalMaturityAmount: quote.totalNetPayoutIfClosed,
                amountCreditedToBank: quote.totalNetPayoutIfClosed,
                amountReinvested: Decimal.zero,
                isPremature: isPremature,
                penaltyApplied: quote.penaltyApplied,
                idempotencyKey: execIdempotencyKey,
                notes: notes
            )
            context.insert(instruction)
            fd.maturityInstructions.append(instruction)
            account.updatedAt = Date()
            try context.save()
            return (instruction, nil)
            
        case .renewPrincipalOnly:
            // Interest paid to bank account; original principal directly rolled over into new FD
            if netInterestToBank > 0 {
                let intTx = BankTransaction(
                    transactionDate: executionDate,
                    transactionType: .fdInterestPayout,
                    entrySide: .credit,
                    amount: netInterestToBank,
                    account: account,
                    linkedFDId: fd.id,
                    linkedFDNameSnapshot: fd.displayName,
                    referenceNumber: fd.fdNumber,
                    txDescription: "FD Renewal Interest Payout – \(fd.displayName)",
                    notes: tdsOnFinal > 0 ? "TDS: \(tdsOnFinal.formattedINR())" : notes,
                    idempotencyKey: "fd-ren-int-\(fd.id.uuidString)"
                )
                context.insert(intTx)
                account.transactions.append(intTx)
                interestBankTxId = intTx.id
            }
            
            if unrecognizedGross > 0 {
                let fdInt = FDInterestTransaction(
                    fixedDeposit: fd,
                    creditDate: executionDate,
                    grossInterest: unrecognizedGross,
                    tdsAmount: tdsOnFinal,
                    interestKind: isPremature ? .prematureClosureInterest : .maturityInterest,
                    creditedToBankAccount: true,
                    linkedBankTransactionId: interestBankTxId,
                    schedulePeriodKey: "maturity-\(fd.id.uuidString)",
                    notes: notes
                )
                context.insert(fdInt)
                fd.interestTransactions.append(fdInt)
                
                let passive = PassiveIncomeEntry(
                    incomeType: .maturityInterest,
                    bankName: account.bankName,
                    bankAccount: account,
                    linkedFDId: fd.id,
                    linkedFDNameSnapshot: fd.displayName,
                    linkedBankTransactionId: interestBankTxId,
                    linkedFDInterestId: fdInt.id,
                    grossAmount: unrecognizedGross,
                    tdsAmount: tdsOnFinal,
                    creditDate: executionDate,
                    idempotencyKey: "pi-fd-mat-\(fd.id.uuidString)",
                    notes: notes
                )
                context.insert(passive)
                account.passiveIncomeEntries.append(passive)
            }
            
            let resolvedY = newTenureYears ?? fd.tenureYears
            let resolvedM = newTenureMonths ?? fd.tenureMonths
            let resolvedD = newTenureDays ?? fd.tenureDays
            let resolvedRate = newRate ?? fd.interestRate
            let resolvedName = (newFDName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                ? newFDName!
                : "\(fd.displayName) (Renewed)"
            
            let newFD = FixedDeposit(
                fdName: resolvedName,
                fdNumber: nil,
                bankAccount: account,
                principalAmount: quote.principalAmount,
                bookingDate: executionDate,
                tenureYears: resolvedY,
                tenureMonths: resolvedM,
                tenureDays: resolvedD,
                interestRate: resolvedRate,
                interestType: newInterestType ?? fd.interestType,
                compoundingFrequency: newCompounding ?? fd.compoundingFrequency,
                payoutFrequency: newPayoutFrequency ?? fd.payoutFrequency,
                calculationConvention: newConvention ?? fd.calculationConvention,
                nominee: fd.nominee,
                notes: "Renewed (Principal Only) from \(fd.displayName)",
                status: .active,
                parentFDId: fd.id,
                deductFromBankBalance: false
            )
            context.insert(newFD)
            account.fixedDeposits.append(newFD)
            
            // Audit-only zero-balance renewal ledger entry (does not alter bank balance)
            let renewalAuditTx = BankTransaction(
                transactionDate: executionDate,
                transactionType: .fdRenewal,
                entrySide: .credit,
                amount: Decimal.zero,
                account: account,
                linkedFDId: newFD.id,
                linkedFDNameSnapshot: newFD.displayName,
                txDescription: "FD Principal Renewed (\(quote.principalAmount.formattedINR())) – \(fd.displayName) → \(newFD.displayName)",
                notes: "Principal rolled over directly without bank cash outflow",
                idempotencyKey: "fd-ren-audit-\(fd.id.uuidString)"
            )
            context.insert(renewalAuditTx)
            account.transactions.append(renewalAuditTx)
            
            fd.status = .renewed
            fd.actualMaturityAmount = quote.totalNetPayoutIfClosed
            fd.actualInterestEarned = quote.grossInterestEarned
            fd.tdsDeductedTotal += tdsOnFinal
            fd.renewedToFDId = newFD.id
            fd.closedAt = executionDate
            fd.updatedAt = Date()
            
            let history = FDRenewalHistory(
                sourceFD: fd,
                sourceFDId: fd.id,
                renewedFDId: newFD.id,
                rootFDId: rootID,
                renewalDate: executionDate,
                renewalType: .renewPrincipalOnly,
                previousPrincipal: quote.principalAmount,
                interestEarned: quote.grossInterestEarned,
                interestPaidOut: netInterestToBank,
                tdsDeducted: tdsOnFinal,
                newPrincipal: newFD.principalAmount,
                newInterestRate: newFD.interestRate,
                newTenureSummary: newFD.tenureSummaryText,
                notes: notes
            )
            context.insert(history)
            fd.renewalHistories.append(history)
            
            let instruction = FDMaturityInstruction(
                fixedDeposit: fd,
                instructionType: .renewPrincipalOnly,
                executionStatus: .executed,
                executionDate: executionDate,
                principalAmount: quote.principalAmount,
                interestAmount: quote.grossInterestEarned,
                tdsAmount: tdsOnFinal,
                totalMaturityAmount: quote.totalNetPayoutIfClosed,
                amountCreditedToBank: netInterestToBank,
                amountReinvested: newFD.principalAmount,
                targetNewFDId: newFD.id,
                isPremature: isPremature,
                penaltyApplied: quote.penaltyApplied,
                idempotencyKey: execIdempotencyKey,
                notes: notes
            )
            context.insert(instruction)
            fd.maturityInstructions.append(instruction)
            account.updatedAt = Date()
            try context.save()
            return (instruction, newFD)
            
        case .renewPrincipalAndInterest:
            // Principal + Net Interest rolled over directly into new FD; interest still counted ONCE in PassiveIncomeEntry
            if unrecognizedGross > 0 {
                let fdInt = FDInterestTransaction(
                    fixedDeposit: fd,
                    creditDate: executionDate,
                    grossInterest: unrecognizedGross,
                    tdsAmount: tdsOnFinal,
                    interestKind: isPremature ? .prematureClosureInterest : .maturityInterest,
                    creditedToBankAccount: false,
                    linkedBankTransactionId: nil,
                    schedulePeriodKey: "maturity-\(fd.id.uuidString)",
                    notes: "Reinvested into renewed FD"
                )
                context.insert(fdInt)
                fd.interestTransactions.append(fdInt)
                
                let passive = PassiveIncomeEntry(
                    incomeType: .maturityInterest,
                    bankName: account.bankName,
                    bankAccount: account,
                    linkedFDId: fd.id,
                    linkedFDNameSnapshot: fd.displayName,
                    linkedBankTransactionId: nil,
                    linkedFDInterestId: fdInt.id,
                    grossAmount: unrecognizedGross,
                    tdsAmount: tdsOnFinal,
                    creditDate: executionDate,
                    idempotencyKey: "pi-fd-mat-\(fd.id.uuidString)",
                    notes: "Reinvested on FD renewal"
                )
                context.insert(passive)
                account.passiveIncomeEntries.append(passive)
            }
            
            let newPrincipal = quote.totalNetPayoutIfClosed
            let resolvedY = newTenureYears ?? fd.tenureYears
            let resolvedM = newTenureMonths ?? fd.tenureMonths
            let resolvedD = newTenureDays ?? fd.tenureDays
            let resolvedRate = newRate ?? fd.interestRate
            let resolvedName = (newFDName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                ? newFDName!
                : "\(fd.displayName) (Compounded Renewal)"
            
            let newFD = FixedDeposit(
                fdName: resolvedName,
                fdNumber: nil,
                bankAccount: account,
                principalAmount: newPrincipal,
                bookingDate: executionDate,
                tenureYears: resolvedY,
                tenureMonths: resolvedM,
                tenureDays: resolvedD,
                interestRate: resolvedRate,
                interestType: newInterestType ?? fd.interestType,
                compoundingFrequency: newCompounding ?? fd.compoundingFrequency,
                payoutFrequency: newPayoutFrequency ?? fd.payoutFrequency,
                calculationConvention: newConvention ?? fd.calculationConvention,
                nominee: fd.nominee,
                notes: "Renewed (Principal + Interest) from \(fd.displayName)",
                status: .active,
                parentFDId: fd.id,
                deductFromBankBalance: false
            )
            context.insert(newFD)
            account.fixedDeposits.append(newFD)
            
            let renewalAuditTx = BankTransaction(
                transactionDate: executionDate,
                transactionType: .fdRenewal,
                entrySide: .credit,
                amount: Decimal.zero,
                account: account,
                linkedFDId: newFD.id,
                linkedFDNameSnapshot: newFD.displayName,
                txDescription: "FD Principal + Interest Renewed (\(newPrincipal.formattedINR())) – \(fd.displayName) → \(newFD.displayName)",
                notes: "Full maturity value reinvested directly; interest \(netUnrecognized.formattedINR()) logged as passive income",
                idempotencyKey: "fd-ren-audit-\(fd.id.uuidString)"
            )
            context.insert(renewalAuditTx)
            account.transactions.append(renewalAuditTx)
            
            fd.status = .renewed
            fd.actualMaturityAmount = quote.totalNetPayoutIfClosed
            fd.actualInterestEarned = quote.grossInterestEarned
            fd.tdsDeductedTotal += tdsOnFinal
            fd.renewedToFDId = newFD.id
            fd.closedAt = executionDate
            fd.updatedAt = Date()
            
            let history = FDRenewalHistory(
                sourceFD: fd,
                sourceFDId: fd.id,
                renewedFDId: newFD.id,
                rootFDId: rootID,
                renewalDate: executionDate,
                renewalType: .renewPrincipalAndInterest,
                previousPrincipal: quote.principalAmount,
                interestEarned: quote.grossInterestEarned,
                interestPaidOut: Decimal.zero,
                tdsDeducted: tdsOnFinal,
                newPrincipal: newFD.principalAmount,
                newInterestRate: newFD.interestRate,
                newTenureSummary: newFD.tenureSummaryText,
                notes: notes
            )
            context.insert(history)
            fd.renewalHistories.append(history)
            
            let instruction = FDMaturityInstruction(
                fixedDeposit: fd,
                instructionType: .renewPrincipalAndInterest,
                executionStatus: .executed,
                executionDate: executionDate,
                principalAmount: quote.principalAmount,
                interestAmount: quote.grossInterestEarned,
                tdsAmount: tdsOnFinal,
                totalMaturityAmount: quote.totalNetPayoutIfClosed,
                amountCreditedToBank: Decimal.zero,
                amountReinvested: newFD.principalAmount,
                targetNewFDId: newFD.id,
                isPremature: isPremature,
                penaltyApplied: quote.penaltyApplied,
                idempotencyKey: execIdempotencyKey,
                notes: notes
            )
            context.insert(instruction)
            fd.maturityInstructions.append(instruction)
            account.updatedAt = Date()
            try context.save()
            return (instruction, newFD)
            
        case .manualDecision:
            fatalError("Handled above")
        }
    }
    
    // MARK: - Renewal Lineage Helpers
    
    static func findRootFDId(for fd: FixedDeposit, in context: ModelContext) -> UUID {
        var current = fd
        var visited: Set<UUID> = [fd.id]
        while let parentID = current.parentFDId, !visited.contains(parentID) {
            var parentDesc = FetchDescriptor<FixedDeposit>(predicate: #Predicate { $0.id == parentID })
            parentDesc.fetchLimit = 1
            guard let parent = (try? context.fetch(parentDesc))?.first else { break }
            visited.insert(parentID)
            current = parent
        }
        return current.id
    }

    static func findRootFDId(for fd: FixedDeposit, in allFDs: [FixedDeposit]) -> UUID {
        var current = fd
        var visited: Set<UUID> = [fd.id]
        while let parentID = current.parentFDId,
              !visited.contains(parentID),
              let parent = allFDs.first(where: { $0.id == parentID }) {
            visited.insert(parentID)
            current = parent
        }
        return current.id
    }
    
    static func renewalChain(for fd: FixedDeposit, in allFDs: [FixedDeposit]) -> [FixedDeposit] {
        let rootID = findRootFDId(for: fd, in: allFDs)
        guard var cursor = allFDs.first(where: { $0.id == rootID }) else {
            return [fd]
        }
        var chain: [FixedDeposit] = [cursor]
        var visited: Set<UUID> = [cursor.id]
        while let nextID = cursor.renewedToFDId,
              !visited.contains(nextID),
              let nextFD = allFDs.first(where: { $0.id == nextID }) {
            visited.insert(nextID)
            chain.append(nextFD)
            cursor = nextFD
        }
        return chain
    }
    
    // MARK: - Formatting
    
    static func formatTenure(years: Int, months: Int, days: Int) -> String {
        var parts: [String] = []
        if years > 0 { parts.append("\(years) yr") }
        if months > 0 { parts.append("\(months) mo") }
        if days > 0 { parts.append("\(days) d") }
        return parts.isEmpty ? "0 d" : parts.joined(separator: " ")
    }
    
    // MARK: - Default Cash in Hand & Cash Withdrawal
    
    @discardableResult
    static func ensureDefaultCashInHandAccount(
        for category: Category? = nil,
        in context: ModelContext
    ) throws -> BankAccount {
        let cashDesc = FetchDescriptor<BankAccount>(
            predicate: #Predicate { $0.isCashInHand == true || $0.accountTypeRaw == "Cash in Hand" }
        )
        let cashAccounts = (try? context.fetch(cashDesc)) ?? []
        if let cat = category {
            if let existingInCat = cashAccounts.first(where: { $0.category?.persistentModelID == cat.persistentModelID }) {
                return existingInCat
            }
        }
        if let anyCash = cashAccounts.first {
            if let cat = category, anyCash.category == nil {
                anyCash.category = cat
                if !cat.bankAccounts.contains(where: { $0.id == anyCash.id }) {
                    cat.bankAccounts.append(anyCash)
                }
                try context.save()
            }
            return anyCash
        }
        
        let cashInst = try findOrCreateInstitution(name: "Cash", shortCode: "CASH", in: context)
        let cashAcc = BankAccount(
            institution: cashInst,
            category: category,
            bankName: "Cash",
            nickname: "Cash in Hand",
            accountType: .cash,
            isCashInHand: true,
            openingBalance: Decimal.zero,
            openingBalanceDate: Date(),
            interestRate: Decimal.zero,
            notes: "Default physical cash wallet funded via bank ATM/cash withdrawals"
        )
        context.insert(cashAcc)
        cashInst.accounts.append(cashAcc)
        if let cat = category {
            cat.bankAccounts.append(cashAcc)
        }
        try context.save()
        return cashAcc
    }
    
    @discardableResult
    static func withdrawCashToHand(
        from bankAccount: BankAccount,
        amount: Decimal,
        date: Date = Date(),
        referenceNumber: String? = nil,
        notes: String? = nil,
        in context: ModelContext
    ) throws -> (debit: BankTransaction, credit: BankTransaction, cashAccount: BankAccount) {
        let cashAcc = try ensureDefaultCashInHandAccount(for: bankAccount.category, in: context)
        guard bankAccount.id != cashAcc.id else {
            throw BankingError.sameAccountTransfer
        }
        let pair = try transferBetweenAccounts(
            from: bankAccount,
            to: cashAcc,
            amount: amount,
            date: date,
            referenceNumber: referenceNumber,
            notes: notes ?? "Cash withdrawn to Cash in Hand",
            in: context
        )
        pair.debit.txDescription = "Cash Withdrawal → Cash in Hand"
        pair.credit.txDescription = "Cash Received from \(bankAccount.displayTitle)"
        try context.save()
        return (pair.debit, pair.credit, cashAcc)
    }
    
    // MARK: - Expense Categories CRUD
    
    static func seedDefaultExpenseCategoriesIfNeeded(in context: ModelContext) throws {
        let count = (try? context.fetchCount(FetchDescriptor<ExpenseCategory>())) ?? 0
        guard count == 0 else { return }
        let defaults: [(String, String, String)] = [
            ("Groceries", "cart.fill", "30D158"),
            ("Dining & Food", "fork.knife", "FF9F0A"),
            ("Transport & Fuel", "car.fill", "0A84FF"),
            ("Bills & Utilities", "bolt.fill", "5E5CE6"),
            ("Shopping", "bag.fill", "BF5AF2"),
            ("Healthcare", "cross.case.fill", "FF453A"),
            ("Travel", "airplane", "64D2FF"),
            ("Entertainment", "film.fill", "FF375F"),
            ("Rent & Housing", "house.fill", "AC8E68"),
            ("Other Expenses", "tag.fill", "8E8E93")
        ]
        for item in defaults {
            let cat = ExpenseCategory(name: item.0, iconName: item.1, colorHex: item.2)
            context.insert(cat)
        }
        try context.save()
    }
    
    @discardableResult
    static func createExpenseCategory(
        name: String,
        iconName: String = "tag.fill",
        colorHex: String = "0A84FF",
        monthlyBudget: Decimal? = nil,
        notes: String? = nil,
        in context: ModelContext
    ) throws -> ExpenseCategory {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            throw BankingError.invalidAmount("Expense category name is required.")
        }
        let cat = ExpenseCategory(
            name: clean,
            iconName: iconName,
            colorHex: colorHex,
            monthlyBudget: monthlyBudget,
            notes: notes
        )
        context.insert(cat)
        try context.save()
        return cat
    }
    
    static func updateExpenseCategory(
        _ category: ExpenseCategory,
        name: String,
        iconName: String,
        colorHex: String,
        monthlyBudget: Decimal?,
        isArchived: Bool,
        notes: String?,
        in context: ModelContext
    ) throws {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            throw BankingError.invalidAmount("Expense category name is required.")
        }
        category.name = clean
        category.iconName = iconName
        category.colorHex = colorHex
        category.monthlyBudget = monthlyBudget
        category.isArchived = isArchived
        category.notes = notes
        try context.save()
    }
    
    static func deleteExpenseCategory(_ category: ExpenseCategory, in context: ModelContext) throws {
        context.delete(category)
        try context.save()
    }
    
    // MARK: - Bank Transaction <-> Expense Linking Helpers
    
    static func setExpenseLink(
        for bankTransaction: BankTransaction,
        linkAsExpense: Bool,
        expenseCategory: ExpenseCategory?,
        merchant: String? = nil,
        in context: ModelContext
    ) throws {
        let targetBankTxID = bankTransaction.id
        var expDesc: FetchDescriptor<ExpenseEntry>
        if let expId = bankTransaction.linkedExpenseId {
            expDesc = FetchDescriptor<ExpenseEntry>(predicate: #Predicate { $0.id == expId || $0.linkedBankTransactionId == targetBankTxID })
        } else {
            expDesc = FetchDescriptor<ExpenseEntry>(predicate: #Predicate { $0.linkedBankTransactionId == targetBankTxID })
        }
        expDesc.fetchLimit = 1
        let existing = (try? context.fetch(expDesc))?.first
        
        if !linkAsExpense {
            if let exp = existing {
                context.delete(exp)
            }
            bankTransaction.linkedExpenseId = nil
            try context.save()
            return
        }
        
        guard bankTransaction.transactionType.canLinkAsExpense && bankTransaction.entrySide == .debit else {
            throw BankingError.invalidAmount("\(bankTransaction.transactionType.rawValue) cannot be marked as an expense.")
        }
        
        if let exp = existing {
            exp.amount = bankTransaction.amount
            exp.expenseDate = bankTransaction.transactionDate
            exp.title = bankTransaction.txDescription
            exp.expenseCategory = expenseCategory
            exp.merchant = merchant
            exp.notes = bankTransaction.notes
        } else {
            let acc = bankTransaction.account
            let source: ExpensePaymentSource = (acc?.isCashInHand == true) ? .cashInHand : .bankAccount
            let exp = ExpenseEntry(
                title: bankTransaction.txDescription,
                amount: bankTransaction.amount,
                expenseDate: bankTransaction.transactionDate,
                expenseCategory: expenseCategory,
                paymentSource: source,
                sourceLabelSnapshot: acc?.displayTitle ?? "Bank Account",
                linkedBankAccountId: acc?.id,
                linkedBankTransactionId: bankTransaction.id,
                merchant: merchant,
                notes: bankTransaction.notes
            )
            context.insert(exp)
            bankTransaction.linkedExpenseId = exp.id
        }
        try context.save()
    }
    
    // MARK: - Credit Cards & Credit Card Transactions
    
    @discardableResult
    static func createCreditCard(
        bankAccount: BankAccount,
        cardName: String,
        lastFourDigits: String? = nil,
        creditLimit: Decimal,
        openingOutstanding: Decimal = Decimal.zero,
        openingDate: Date = Date(),
        billingCycleDay: Int = 15,
        paymentDueDay: Int = 5,
        notes: String? = nil,
        in context: ModelContext
    ) throws -> CreditCard {
        let cleanName = cardName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else {
            throw BankingError.invalidAmount("Credit card name is required.")
        }
        guard creditLimit > 0 else {
            throw BankingError.invalidAmount("Credit limit must be greater than zero.")
        }
        guard openingOutstanding <= creditLimit else {
            throw BankingError.invalidAmount("Opening outstanding cannot exceed the credit limit.")
        }
        
        let card = CreditCard(
            cardName: cleanName,
            lastFourDigits: lastFourDigits,
            bankAccount: bankAccount,
            creditLimit: creditLimit,
            openingOutstanding: openingOutstanding,
            openingDate: openingDate,
            billingCycleDay: billingCycleDay,
            paymentDueDay: paymentDueDay,
            notes: notes
        )
        context.insert(card)
        bankAccount.creditCards.append(card)
        bankAccount.updatedAt = Date()
        try context.save()
        return card
    }
    
    @discardableResult
    static func recordCreditCardTransaction(
        card: CreditCard,
        type: CreditCardTransactionType = .purchase,
        amount: Decimal,
        date: Date = Date(),
        description: String,
        merchant: String? = nil,
        markAsExpense: Bool = false,
        expenseCategory: ExpenseCategory? = nil,
        referenceNumber: String? = nil,
        notes: String? = nil,
        in context: ModelContext
    ) throws -> CreditCardTransaction {
        guard amount > 0 else {
            throw BankingError.invalidAmount("Transaction amount must be greater than zero.")
        }
        if type == .purchase || type == .feeOrInterest {
            let projectedOutstanding = card.currentOutstanding + amount
            guard projectedOutstanding <= card.creditLimit else {
                throw BankingError.invalidAmount("Exceeds credit limit (\(card.creditLimit.formattedINR())). Available credit: \(card.availableCredit.formattedINR()).")
            }
        }
        if markAsExpense && !type.canLinkAsExpense {
            throw BankingError.invalidAmount("\(type.rawValue) cannot be marked as an expense.")
        }
        
        let finalDesc = description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (merchant?.isEmpty == false ? merchant! : type.rawValue)
            : description.trimmingCharacters(in: .whitespacesAndNewlines)
        
        let ccTx = CreditCardTransaction(
            creditCard: card,
            transactionDate: date,
            transactionType: type,
            amount: amount,
            merchant: merchant,
            txDescription: finalDesc,
            isMarkedAsExpense: markAsExpense,
            referenceNumber: referenceNumber,
            notes: notes
        )
        context.insert(ccTx)
        card.transactions.append(ccTx)
        
        if markAsExpense {
            let exp = ExpenseEntry(
                title: finalDesc,
                amount: amount,
                expenseDate: date,
                expenseCategory: expenseCategory,
                paymentSource: .creditCard,
                sourceLabelSnapshot: card.displayTitle,
                linkedCreditCardId: card.id,
                linkedCreditCardTransactionId: ccTx.id,
                merchant: merchant,
                notes: notes
            )
            context.insert(exp)
            ccTx.linkedExpenseId = exp.id
        }
        
        card.updatedAt = Date()
        try context.save()
        return ccTx
    }
    
    @discardableResult
    static func payCreditCardBill(
        card: CreditCard,
        fromBankAccount: BankAccount,
        amount: Decimal,
        date: Date = Date(),
        referenceNumber: String? = nil,
        notes: String? = nil,
        in context: ModelContext
    ) throws -> (bankTx: BankTransaction, cardTx: CreditCardTransaction) {
        guard amount > 0 else {
            throw BankingError.invalidAmount("Bill payment amount must be greater than zero.")
        }
        guard !fromBankAccount.isCashInHand else {
            throw BankingError.invalidAmount("Please select a bank account to pay the credit card bill.")
        }
        
        let bankTx = BankTransaction(
            transactionDate: date,
            transactionType: .creditCardBillPayment,
            entrySide: .debit,
            amount: amount,
            account: fromBankAccount,
            linkedCreditCardId: card.id,
            referenceNumber: referenceNumber,
            txDescription: "Credit Card Bill Paid – \(card.displayTitle)",
            notes: notes
        )
        let cardTx = CreditCardTransaction(
            creditCard: card,
            transactionDate: date,
            transactionType: .billPayment,
            amount: amount,
            merchant: fromBankAccount.bankName,
            txDescription: "Bill Payment from \(fromBankAccount.displayTitle)",
            isMarkedAsExpense: false,
            linkedBankAccountId: fromBankAccount.id,
            linkedBankTransactionId: bankTx.id,
            referenceNumber: referenceNumber,
            notes: notes
        )
        bankTx.linkedCreditCardTransactionId = cardTx.id
        
        context.insert(bankTx)
        context.insert(cardTx)
        fromBankAccount.transactions.append(bankTx)
        card.transactions.append(cardTx)
        fromBankAccount.updatedAt = Date()
        card.updatedAt = Date()
        
        try context.save()
        return (bankTx, cardTx)
    }
    
    static func updateCreditCardTransaction(
        _ ccTx: CreditCardTransaction,
        amount: Decimal,
        date: Date,
        description: String,
        merchant: String?,
        markAsExpense: Bool,
        expenseCategory: ExpenseCategory?,
        referenceNumber: String?,
        notes: String?,
        in context: ModelContext
    ) throws {
        guard amount > 0 else {
            throw BankingError.invalidAmount("Transaction amount must be greater than zero.")
        }
        if let card = ccTx.creditCard, (ccTx.transactionType == .purchase || ccTx.transactionType == .feeOrInterest) {
            let projected = (card.currentOutstanding - ccTx.amount) + amount
            guard projected <= card.creditLimit else {
                throw BankingError.invalidAmount("Edited amount exceeds credit limit (\(card.creditLimit.formattedINR())).")
            }
        }
        if markAsExpense && !ccTx.transactionType.canLinkAsExpense {
            throw BankingError.invalidAmount("\(ccTx.transactionType.rawValue) cannot be marked as an expense.")
        }
        
        ccTx.amount = amount.rounded(scale: 2)
        ccTx.transactionDate = date
        ccTx.txDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        ccTx.merchant = merchant?.trimmingCharacters(in: .whitespacesAndNewlines)
        ccTx.isMarkedAsExpense = markAsExpense
        ccTx.referenceNumber = referenceNumber?.trimmingCharacters(in: .whitespacesAndNewlines)
        ccTx.notes = notes?.trimmingCharacters(in: .whitespacesAndNewlines)
        
        let ccTxID = ccTx.id
        // Sync paired bank bill payment if applicable
        if let bankTxId = ccTx.linkedBankTransactionId {
            let bankTxDesc = FetchDescriptor<BankTransaction>(predicate: #Predicate { $0.id == bankTxId })
            let matchingBankTxs = (try? context.fetch(bankTxDesc)) ?? []
            for bTx in matchingBankTxs {
                bTx.amount = ccTx.amount
                bTx.transactionDate = date
                bTx.referenceNumber = ccTx.referenceNumber
                bTx.notes = ccTx.notes
                bTx.account?.updatedAt = Date()
            }
        }
        
        // Sync linked ExpenseEntry
        var expDesc: FetchDescriptor<ExpenseEntry>
        if let expId = ccTx.linkedExpenseId {
            expDesc = FetchDescriptor<ExpenseEntry>(predicate: #Predicate { $0.id == expId || $0.linkedCreditCardTransactionId == ccTxID })
        } else {
            expDesc = FetchDescriptor<ExpenseEntry>(predicate: #Predicate { $0.linkedCreditCardTransactionId == ccTxID })
        }
        expDesc.fetchLimit = 1
        let existingExp = (try? context.fetch(expDesc))?.first
        if markAsExpense {
            if let exp = existingExp {
                exp.title = ccTx.txDescription
                exp.amount = ccTx.amount
                exp.expenseDate = date
                exp.expenseCategory = expenseCategory
                exp.merchant = ccTx.merchant
                exp.notes = ccTx.notes
            } else {
                let exp = ExpenseEntry(
                    title: ccTx.txDescription,
                    amount: ccTx.amount,
                    expenseDate: date,
                    expenseCategory: expenseCategory,
                    paymentSource: .creditCard,
                    sourceLabelSnapshot: ccTx.creditCard?.displayTitle ?? "Credit Card",
                    linkedCreditCardId: ccTx.creditCard?.id,
                    linkedCreditCardTransactionId: ccTx.id,
                    merchant: ccTx.merchant,
                    notes: ccTx.notes
                )
                context.insert(exp)
                ccTx.linkedExpenseId = exp.id
            }
        } else if let exp = existingExp {
            context.delete(exp)
            ccTx.linkedExpenseId = nil
        }
        
        ccTx.creditCard?.updatedAt = Date()
        try context.save()
    }
    
    static func deleteCreditCardTransaction(_ ccTx: CreditCardTransaction, in context: ModelContext) throws {
        let ccTxID = ccTx.id
        // Delete linked ExpenseEntry
        let expDesc: FetchDescriptor<ExpenseEntry>
        if let expId = ccTx.linkedExpenseId {
            expDesc = FetchDescriptor<ExpenseEntry>(predicate: #Predicate { $0.id == expId || $0.linkedCreditCardTransactionId == ccTxID })
        } else {
            expDesc = FetchDescriptor<ExpenseEntry>(predicate: #Predicate { $0.linkedCreditCardTransactionId == ccTxID })
        }
        let matchingExps = (try? context.fetch(expDesc)) ?? []
        for exp in matchingExps {
            context.delete(exp)
        }
        
        // Delete paired BankTransaction if this was a bill payment
        if let bankTxId = ccTx.linkedBankTransactionId {
            let bankTxDesc = FetchDescriptor<BankTransaction>(
                predicate: #Predicate { $0.id == bankTxId || $0.linkedCreditCardTransactionId == ccTxID }
            )
            let matchingBankTxs = (try? context.fetch(bankTxDesc)) ?? []
            for bTx in matchingBankTxs {
                if let acc = bTx.account {
                    acc.transactions.removeAll { $0.id == bTx.id }
                    acc.updatedAt = Date()
                }
                context.delete(bTx)
            }
        }
        
        if let card = ccTx.creditCard {
            card.transactions.removeAll { $0.id == ccTx.id }
            card.updatedAt = Date()
        }
        context.delete(ccTx)
        try context.save()
    }
}
