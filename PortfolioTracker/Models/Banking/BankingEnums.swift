//
//  BankingEnums.swift
//  PortfolioTracker
//
//  Enums and value types for the Banking & Fixed Deposit Management module.
//

import Foundation
import SwiftUI

enum BankAccountType: String, CaseIterable, Identifiable, Codable {
    case savings = "Savings"
    case current = "Current"
    case salary = "Salary"
    case cash = "Cash in Hand"
    case other = "Other"
    
    var id: String { rawValue }
    
    var icon: String {
        switch self {
        case .savings: return "banknote.fill"
        case .current: return "building.2.fill"
        case .salary: return "briefcase.fill"
        case .cash: return "wallet.pass.fill"
        case .other: return "creditcard.fill"
        }
    }
}

enum BankAccountStatus: String, CaseIterable, Identifiable, Codable {
    case active = "Active"
    case inactive = "Inactive"
    case archived = "Archived"
    
    var id: String { rawValue }
    
    var color: Color {
        switch self {
        case .active: return AppTheme.profit
        case .inactive: return AppTheme.warning
        case .archived: return .secondary
        }
    }
}

enum InterestFrequency: String, CaseIterable, Identifiable, Codable {
    case monthly = "Monthly"
    case quarterly = "Quarterly"
    case halfYearly = "Half-yearly"
    case yearly = "Yearly"
    
    var id: String { rawValue }
    
    var periodsPerYear: Int {
        switch self {
        case .monthly: return 12
        case .quarterly: return 4
        case .halfYearly: return 2
        case .yearly: return 1
        }
    }
    
    var monthsPerPeriod: Int {
        switch self {
        case .monthly: return 1
        case .quarterly: return 3
        case .halfYearly: return 6
        case .yearly: return 12
        }
    }
}

enum BankTransactionType: String, CaseIterable, Identifiable, Codable {
    case openingBalance = "Opening Balance"
    case deposit = "Deposit"
    case salaryCredit = "Salary / Income Credit"
    case dividendCredit = "Dividend / Payout Credit"
    case refundCashback = "Refund / Cashback"
    case reimbursement = "Reimbursement"
    case rentalIncome = "Rental / Side Income"
    case loanProceeds = "Loan / Borrowed Credit"
    case withdrawal = "Withdrawal"
    case upiTransfer = "UPI / Online Transfer Out"
    case billUtilityPayment = "Bill / Utility Payment"
    case cashSpend = "Cash Spend"
    case atmCashWithdrawal = "ATM / Branch Cash Withdrawal"
    case emiLoanPayment = "EMI / Loan Repayment"
    case subscriptionPayment = "Subscription / Auto-Debit"
    case insurancePremium = "Insurance Premium"
    case taxPayment = "Tax / Advance Tax"
    case interestCredit = "Interest Credit"
    case bankTransferIn = "Bank Transfer In"
    case bankTransferOut = "Bank Transfer Out"
    case fdCreation = "FD Creation"
    case fdClosure = "FD Closure"
    case fdInterestPayout = "FD Interest Payout"
    case fdRenewal = "FD Renewal"
    case tdsDeduction = "TDS Deduction"
    case bankCharges = "Bank Charges"
    case investmentOutflow = "Investment Outflow"
    case investmentRedemption = "Investment Redemption"
    case creditCardBillPayment = "Credit Card Bill Payment"
    case adjustment = "Adjustment"
    
    var id: String { rawValue }
    
    var defaultSide: LedgerEntrySide {
        switch self {
        case .openingBalance, .deposit, .salaryCredit, .interestCredit, .dividendCredit,
             .refundCashback, .reimbursement, .rentalIncome, .loanProceeds,
             .bankTransferIn, .fdClosure, .fdInterestPayout, .investmentRedemption:
            return .credit
        case .withdrawal, .upiTransfer, .billUtilityPayment, .cashSpend, .atmCashWithdrawal,
             .emiLoanPayment, .subscriptionPayment, .insurancePremium, .taxPayment,
             .bankTransferOut, .fdCreation, .tdsDeduction, .bankCharges,
             .investmentOutflow, .creditCardBillPayment:
            return .debit
        case .fdRenewal, .adjustment:
            return .credit
        }
    }
    
    var icon: String {
        switch self {
        case .openingBalance: return "flag.fill"
        case .deposit: return "arrow.down.circle.fill"
        case .salaryCredit: return "briefcase.fill"
        case .dividendCredit: return "gift.fill"
        case .refundCashback: return "arrow.uturn.backward.circle.fill"
        case .reimbursement: return "person.crop.circle.badge.checkmark"
        case .rentalIncome: return "house.fill"
        case .loanProceeds: return "banknote.fill"
        case .withdrawal: return "arrow.up.circle.fill"
        case .upiTransfer: return "qrcode"
        case .billUtilityPayment: return "bolt.circle.fill"
        case .cashSpend: return "bag.fill"
        case .atmCashWithdrawal: return "banknote"
        case .emiLoanPayment: return "calendar.badge.minus"
        case .subscriptionPayment: return "repeat.circle.fill"
        case .insurancePremium: return "shield.lefthalf.filled"
        case .taxPayment: return "doc.plaintext.fill"
        case .interestCredit: return "percent"
        case .bankTransferIn: return "arrow.down.left.circle.fill"
        case .bankTransferOut: return "arrow.up.right.circle.fill"
        case .fdCreation: return "lock.shield.fill"
        case .fdClosure: return "lock.open.fill"
        case .fdInterestPayout: return "indianrupeesign.circle.fill"
        case .fdRenewal: return "arrow.triangle.2.circlepath.circle.fill"
        case .tdsDeduction: return "doc.text.fill"
        case .bankCharges: return "minus.circle.fill"
        case .investmentOutflow: return "chart.line.uptrend.xyaxis.circle.fill"
        case .investmentRedemption: return "arrow.down.doc.fill"
        case .creditCardBillPayment: return "creditcard.and.123"
        case .adjustment: return "slider.horizontal.3"
        }
    }
    
    var isTransfer: Bool {
        self == .bankTransferIn || self == .bankTransferOut
    }
    
    var isInterestIncome: Bool {
        self == .interestCredit || self == .fdInterestPayout
    }
    
    var isInvestmentFlow: Bool {
        self == .investmentOutflow || self == .investmentRedemption
    }
    
    /// Only genuine spending/fee debits may be optionally linked as an Expense.
    /// Investments, redemptions, transfers, FD creations, and Credit Card bill payments cannot be marked as expenses.
    var canLinkAsExpense: Bool {
        switch self {
        case .withdrawal, .upiTransfer, .billUtilityPayment, .cashSpend,
             .emiLoanPayment, .subscriptionPayment, .insurancePremium,
             .taxPayment, .bankCharges:
            return true
        case .adjustment:
            return true // only if debit side, enforced in service
        default:
            return false
        }
    }

    static func manualCreditTypes(forCashAccount: Bool) -> [BankTransactionType] {
        if forCashAccount {
            return [.deposit, .salaryCredit, .refundCashback, .reimbursement, .rentalIncome, .loanProceeds]
        }
        return [
            .deposit, .salaryCredit, .interestCredit, .dividendCredit,
            .refundCashback, .reimbursement, .rentalIncome, .loanProceeds,
            .investmentRedemption
        ]
    }

    static func manualDebitTypes(forCashAccount: Bool) -> [BankTransactionType] {
        if forCashAccount {
            return [
                .cashSpend, .withdrawal, .upiTransfer, .billUtilityPayment,
                .emiLoanPayment, .subscriptionPayment, .bankCharges
            ]
        }
        return [
            .withdrawal, .upiTransfer, .billUtilityPayment, .atmCashWithdrawal,
            .cashSpend, .emiLoanPayment, .subscriptionPayment, .insurancePremium,
            .taxPayment, .tdsDeduction, .bankCharges, .investmentOutflow
        ]
    }
}

enum CreditCardStatus: String, CaseIterable, Identifiable, Codable {
    case active = "Active"
    case blocked = "Blocked"
    case closed = "Closed"
    
    var id: String { rawValue }
    
    var color: Color {
        switch self {
        case .active: return AppTheme.profit
        case .blocked: return AppTheme.warning
        case .closed: return .secondary
        }
    }
}

enum CreditCardTransactionType: String, CaseIterable, Identifiable, Codable {
    case purchase = "Purchase"
    case feeOrInterest = "Fee / Interest"
    case billPayment = "Bill Payment"
    case refundOrCashback = "Refund / Cashback"
    case adjustment = "Adjustment"
    
    var id: String { rawValue }
    
    /// +1 increases outstanding dues; -1 reduces outstanding dues.
    var outstandingSign: Decimal {
        switch self {
        case .purchase, .feeOrInterest, .adjustment:
            return 1
        case .billPayment, .refundOrCashback:
            return -1
        }
    }
    
    var canLinkAsExpense: Bool {
        self == .purchase || self == .feeOrInterest
    }
    
    var icon: String {
        switch self {
        case .purchase: return "cart.fill"
        case .feeOrInterest: return "percent"
        case .billPayment: return "checkmark.circle.fill"
        case .refundOrCashback: return "arrow.uturn.backward.circle.fill"
        case .adjustment: return "slider.horizontal.3"
        }
    }
}

enum ExpensePaymentSource: String, CaseIterable, Identifiable, Codable {
    case cashInHand = "Cash in Hand"
    case bankAccount = "Bank Account"
    case creditCard = "Credit Card"
    
    var id: String { rawValue }
    
    var icon: String {
        switch self {
        case .cashInHand: return "wallet.pass.fill"
        case .bankAccount: return "building.columns.fill"
        case .creditCard: return "creditcard.fill"
        }
    }
}

enum ExpensePeriodType: String, CaseIterable, Identifiable {
    case monthly = "Monthly"
    case yearly = "Yearly"
    case decadely = "Decadely (10Y)"
    
    var id: String { rawValue }
}

enum LedgerEntrySide: String, CaseIterable, Identifiable, Codable {
    case credit = "Credit"
    case debit = "Debit"
    
    var id: String { rawValue }
    
    var signMultiplier: Decimal {
        switch self {
        case .credit: return 1
        case .debit: return -1
        }
    }
}

enum FDInterestType: String, CaseIterable, Identifiable, Codable {
    case cumulative = "Cumulative"
    case nonCumulative = "Non-Cumulative"
    
    var id: String { rawValue }
}

enum DepositKind: String, CaseIterable, Identifiable, Codable {
    case fixedDeposit = "Fixed Deposit (FD)"
    case recurringDeposit = "Recurring Deposit (RD)"
    
    var id: String { rawValue }
    
    var shortLabel: String {
        switch self {
        case .fixedDeposit: return "FD"
        case .recurringDeposit: return "RD"
        }
    }
}

enum FDPayoutFrequency: String, CaseIterable, Identifiable, Codable {
    case atMaturity = "At Maturity"
    case monthly = "Monthly"
    case quarterly = "Quarterly"
    case halfYearly = "Half-yearly"
    case yearly = "Yearly"
    
    var id: String { rawValue }
    
    var periodsPerYear: Int {
        switch self {
        case .atMaturity: return 1
        case .monthly: return 12
        case .quarterly: return 4
        case .halfYearly: return 2
        case .yearly: return 1
        }
    }
    
    var monthsPerPeriod: Int {
        switch self {
        case .atMaturity: return 0
        case .monthly: return 1
        case .quarterly: return 3
        case .halfYearly: return 6
        case .yearly: return 12
        }
    }
}

enum FDCalculationConvention: String, CaseIterable, Identifiable, Codable {
    case indianQuarterly = "Indian Bank Quarterly Compounding"
    case compoundActual365 = "Compound Actual/365"
    case compoundActualActual = "Compound Actual/Actual"
    case simpleInterest = "Simple Interest (Actual/365)"
    
    var id: String { rawValue }
    
    var shortName: String {
        switch self {
        case .indianQuarterly: return "Indian Quarterly"
        case .compoundActual365: return "Actual/365"
        case .compoundActualActual: return "Actual/Actual"
        case .simpleInterest: return "Simple Interest"
        }
    }
}

enum FDStatus: String, CaseIterable, Identifiable, Codable {
    case active = "Active"
    case awaitingInstructions = "Awaiting Instructions"
    case closed = "Closed"
    case prematurelyClosed = "Prematurely Closed"
    case renewed = "Renewed"
    
    var id: String { rawValue }
    
    var isOpen: Bool {
        self == .active || self == .awaitingInstructions
    }
    
    var color: Color {
        switch self {
        case .active: return AppTheme.profit
        case .awaitingInstructions: return AppTheme.warning
        case .closed: return .secondary
        case .prematurelyClosed: return AppTheme.loss
        case .renewed: return AppTheme.accent
        }
    }
}

enum FDInterestKind: String, CaseIterable, Identifiable, Codable {
    case periodicPayout = "Periodic Payout"
    case cumulativeAccrual = "Cumulative Accrual"
    case maturityInterest = "Maturity Interest"
    case prematureClosureInterest = "Premature Closure Interest"
    
    var id: String { rawValue }
}

enum FDMaturityInstructionType: String, CaseIterable, Identifiable, Codable {
    case closeFD = "Close FD"
    case renewPrincipalOnly = "Renew Principal Only"
    case renewPrincipalAndInterest = "Renew Principal + Interest"
    case manualDecision = "Manual Decision"
    
    var id: String { rawValue }
    
    var subtitle: String {
        switch self {
        case .closeFD:
            return "Return principal and accrued interest to linked bank account"
        case .renewPrincipalOnly:
            return "Reinvest principal in a new FD; credit interest to bank account"
        case .renewPrincipalAndInterest:
            return "Reinvest complete maturity value (principal + net interest) into a new FD"
        case .manualDecision:
            return "Defer decision and keep FD under Awaiting Instructions"
        }
    }
}

enum FDMaturityExecutionStatus: String, CaseIterable, Identifiable, Codable {
    case pending = "Pending"
    case confirmed = "Confirmed"
    case executed = "Executed"
    case deferred = "Deferred"
    
    var id: String { rawValue }
}

enum FDRenewalType: String, CaseIterable, Identifiable, Codable {
    case renewPrincipalOnly = "Renew Principal Only"
    case renewPrincipalAndInterest = "Renew Principal + Interest"
    
    var id: String { rawValue }
}

enum BankIncomeType: String, CaseIterable, Identifiable, Codable {
    case savingsInterest = "Savings Interest"
    case fdInterest = "FD Interest"
    case monthlyFDInterest = "Monthly FD Interest"
    case quarterlyFDInterest = "Quarterly FD Interest"
    case halfYearlyFDInterest = "Half-Yearly FD Interest"
    case maturityInterest = "Maturity Interest"
    case otherBankInterest = "Other Bank Interest"
    
    var id: String { rawValue }
    
    var categoryBucket: String {
        switch self {
        case .savingsInterest, .otherBankInterest:
            return "Bank Savings Interest"
        case .fdInterest, .monthlyFDInterest, .quarterlyFDInterest, .halfYearlyFDInterest, .maturityInterest:
            return "FD Interest"
        }
    }

    var isBankInterest: Bool {
        true
    }
}

enum FDAlertUrgency: String, CaseIterable, Identifiable {
    case actionRequired = "Action Required"
    case nearMaturity = "Near Maturity (0–7 Days)"
    case upcoming = "Upcoming (8–30 Days)"
    case normal = "Normal (> 30 Days)"
    case closed = "Closed / Renewed"
    
    var id: String { rawValue }
    
    var color: Color {
        switch self {
        case .actionRequired: return AppTheme.loss
        case .nearMaturity: return Color.orange
        case .upcoming: return AppTheme.warning
        case .normal: return AppTheme.profit
        case .closed: return .secondary
        }
    }
}
