//
//  FixedDeposit.swift
//  PortfolioTracker
//

import Foundation
import SwiftData

@Model
final class FixedDeposit {
    #Index<FixedDeposit>([\.id], [\.maturityDate], [\.statusRaw], [\.parentFDId])
    var id: UUID = UUID()
    var fdName: String = ""
    var fdNumber: String? = nil
    var depositKindRaw: String = DepositKind.fixedDeposit.rawValue
    var monthlyInstallment: Decimal? = nil
    var totalInstallmentsCount: Int? = nil
    var installmentsPaidCount: Int? = nil
    var bankAccount: BankAccount?
    var principalAmount: Decimal = Decimal.zero
    var bookingDate: Date = Date()
    var tenureYears: Int = 1
    var tenureMonths: Int = 0
    var tenureDays: Int = 0
    var maturityDate: Date = Date()
    var interestRate: Decimal = Decimal.zero
    var interestTypeRaw: String = FDInterestType.cumulative.rawValue
    var compoundingFrequencyRaw: String = InterestFrequency.quarterly.rawValue
    var payoutFrequencyRaw: String = FDPayoutFrequency.atMaturity.rawValue
    var calculationConventionRaw: String = FDCalculationConvention.indianQuarterly.rawValue
    var projectedMaturityAmount: Decimal = Decimal.zero
    var bankConfirmedMaturityAmount: Decimal? = nil
    var actualMaturityAmount: Decimal? = nil
    var actualInterestEarned: Decimal? = nil
    var prematurePenaltyRate: Decimal? = nil
    var tdsDeductedTotal: Decimal = Decimal.zero
    var nominee: String? = nil
    var notes: String? = nil
    var statusRaw: String = FDStatus.active.rawValue
    var parentFDId: UUID? = nil
    var renewedToFDId: UUID? = nil
    var deductFromBankBalance: Bool = true
    var closedAt: Date? = nil
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    
    @Relationship(deleteRule: .cascade, inverse: \FDInterestTransaction.fixedDeposit)
    var interestTransactions: [FDInterestTransaction] = []
    
    @Relationship(deleteRule: .cascade, inverse: \FDMaturityInstruction.fixedDeposit)
    var maturityInstructions: [FDMaturityInstruction] = []
    
    @Relationship(deleteRule: .cascade, inverse: \FDRenewalHistory.sourceFD)
    var renewalHistories: [FDRenewalHistory] = []
    
    var interestType: FDInterestType {
        get { FDInterestType(rawValue: interestTypeRaw) ?? .cumulative }
        set { interestTypeRaw = newValue.rawValue }
    }
    
    var compoundingFrequency: InterestFrequency {
        get { InterestFrequency(rawValue: compoundingFrequencyRaw) ?? .quarterly }
        set { compoundingFrequencyRaw = newValue.rawValue }
    }
    
    var payoutFrequency: FDPayoutFrequency {
        get { FDPayoutFrequency(rawValue: payoutFrequencyRaw) ?? .atMaturity }
        set { payoutFrequencyRaw = newValue.rawValue }
    }
    
    var calculationConvention: FDCalculationConvention {
        get { FDCalculationConvention(rawValue: calculationConventionRaw) ?? .indianQuarterly }
        set { calculationConventionRaw = newValue.rawValue }
    }
    
    var status: FDStatus {
        get { FDStatus(rawValue: statusRaw) ?? .active }
        set { statusRaw = newValue.rawValue }
    }
    
    var depositKind: DepositKind {
        get { DepositKind(rawValue: depositKindRaw) ?? .fixedDeposit }
        set { depositKindRaw = newValue.rawValue }
    }
    
    var isRecurringDeposit: Bool {
        depositKind == .recurringDeposit
    }
    
    var displayName: String {
        let trimmed = fdName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let bank = bankAccount?.bankName ?? "Bank"
        return isRecurringDeposit ? "\(bank) Recurring Deposit" : "\(bank) Fixed Deposit"
    }
    
    var effectiveExpectedMaturityAmount: Decimal {
        if let confirmed = bankConfirmedMaturityAmount, confirmed > 0 {
            return confirmed
        }
        return projectedMaturityAmount
    }
    
    var expectedTotalInterest: Decimal {
        if isRecurringDeposit {
            let totalInvestedProjected = (monthlyInstallment ?? Decimal.zero) * Decimal(totalInstallmentsCount ?? max(1, tenureYears * 12 + tenureMonths))
            return max(Decimal.zero, effectiveExpectedMaturityAmount - totalInvestedProjected)
        }
        if interestType == .cumulative {
            return max(Decimal.zero, effectiveExpectedMaturityAmount - principalAmount)
        } else {
            return BankingCalculator.projectedNonCumulativeTotalInterest(
                principal: principalAmount,
                annualRatePercent: interestRate,
                bookingDate: bookingDate,
                maturityDate: maturityDate,
                convention: calculationConvention
            )
        }
    }
    
    var totalTenureDays: Int {
        BankingCalculator.daysBetween(bookingDate, maturityDate)
    }
    
    func elapsedDays(asOf date: Date = Date()) -> Int {
        let total = totalTenureDays
        let raw = BankingCalculator.daysBetween(bookingDate, date)
        return min(max(0, raw), total)
    }
    
    func remainingDays(asOf date: Date = Date()) -> Int {
        max(0, BankingCalculator.daysBetween(date, maturityDate))
    }
    
    var tenureProgress: Double {
        let total = totalTenureDays
        guard total > 0 else { return 1.0 }
        return min(1.0, max(0.0, Double(elapsedDays()) / Double(total)))
    }
    
    var tenureSummaryText: String {
        var parts: [String] = []
        if tenureYears > 0 { parts.append("\(tenureYears)y") }
        if tenureMonths > 0 { parts.append("\(tenureMonths)m") }
        if tenureDays > 0 { parts.append("\(tenureDays)d") }
        return parts.isEmpty ? "\(totalTenureDays)d" : parts.joined(separator: " ")
    }
    
    /// Total gross interest already credited/recognized in FDInterestTransaction records.
    var totalCreditedGrossInterest: Decimal {
        interestTransactions.reduce(Decimal.zero) { $0 + $1.grossInterest }
    }
    
    var totalCreditedNetInterest: Decimal {
        interestTransactions.reduce(Decimal.zero) { $0 + $1.netInterest }
    }
    
    var totalPaidOutToBankGrossInterest: Decimal {
        interestTransactions.filter { $0.creditedToBankAccount }.reduce(Decimal.zero) { $0 + $1.grossInterest }
    }
    
    /// Accrued interest earned up to `asOf` date (for cumulative: compounded accrual; for non-cumulative: unpaid stub accrual since last payout).
    func accruedInterestToDate(asOf date: Date = Date()) -> Decimal {
        BankingCalculator.accruedInterest(for: self, asOf: date)
    }
    
    /// Portfolio valuation of this FD as of `date`.
    func currentValuation(asOf date: Date = Date()) -> Decimal {
        BankingCalculator.currentFDValue(for: self, asOf: date)
    }
    
    func urgencyStatus(asOf date: Date = Date()) -> FDAlertUrgency {
        guard status.isOpen else { return .closed }
        let startToday = Calendar.current.startOfDay(for: date)
        let startMat = Calendar.current.startOfDay(for: maturityDate)
        if status == .awaitingInstructions || startMat < startToday {
            return .actionRequired
        }
        let rem = remainingDays(asOf: startToday)
        if rem <= 7 {
            return .nearMaturity
        } else if rem <= 30 {
            return .upcoming
        }
        return .normal
    }
    
    init(
        id: UUID = UUID(),
        fdName: String = "",
        fdNumber: String? = nil,
        depositKind: DepositKind = .fixedDeposit,
        monthlyInstallment: Decimal? = nil,
        totalInstallmentsCount: Int? = nil,
        installmentsPaidCount: Int? = nil,
        bankAccount: BankAccount? = nil,
        principalAmount: Decimal,
        bookingDate: Date = Date(),
        tenureYears: Int = 1,
        tenureMonths: Int = 0,
        tenureDays: Int = 0,
        maturityDate: Date? = nil,
        interestRate: Decimal,
        interestType: FDInterestType = .cumulative,
        compoundingFrequency: InterestFrequency = .quarterly,
        payoutFrequency: FDPayoutFrequency = .atMaturity,
        calculationConvention: FDCalculationConvention = .indianQuarterly,
        bankConfirmedMaturityAmount: Decimal? = nil,
        nominee: String? = nil,
        notes: String? = nil,
        status: FDStatus = .active,
        parentFDId: UUID? = nil,
        deductFromBankBalance: Bool = true,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.fdName = fdName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.fdNumber = fdNumber?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.depositKindRaw = depositKind.rawValue
        self.monthlyInstallment = monthlyInstallment
        self.totalInstallmentsCount = totalInstallmentsCount
        self.installmentsPaidCount = installmentsPaidCount
        self.bankAccount = bankAccount
        self.principalAmount = principalAmount
        self.bookingDate = bookingDate
        self.tenureYears = max(0, tenureYears)
        self.tenureMonths = max(0, tenureMonths)
        self.tenureDays = max(0, tenureDays)
        
        let resolvedMaturity = maturityDate ?? BankingCalculator.calculateMaturityDate(
            bookingDate: bookingDate,
            years: max(0, tenureYears),
            months: max(0, tenureMonths),
            days: max(0, tenureDays)
        )
        self.maturityDate = resolvedMaturity
        self.interestRate = interestRate
        self.interestTypeRaw = (depositKind == .recurringDeposit ? FDInterestType.cumulative : interestType).rawValue
        self.compoundingFrequencyRaw = compoundingFrequency.rawValue
        self.payoutFrequencyRaw = (depositKind == .recurringDeposit || interestType == .cumulative ? FDPayoutFrequency.atMaturity : payoutFrequency).rawValue
        self.calculationConventionRaw = calculationConvention.rawValue
        self.bankConfirmedMaturityAmount = bankConfirmedMaturityAmount
        
        if depositKind == .recurringDeposit {
            let instAmt = monthlyInstallment ?? principalAmount
            let totalMonths = totalInstallmentsCount ?? max(1, (max(0, tenureYears) * 12) + max(0, tenureMonths))
            self.projectedMaturityAmount = BankingCalculator.calculateRDMaturity(
                monthlyInstallment: instAmt,
                annualRatePercent: interestRate,
                totalMonths: totalMonths,
                compounding: compoundingFrequency
            )
        } else if interestType == .cumulative {
            self.projectedMaturityAmount = BankingCalculator.calculateCumulativeMaturity(
                principal: principalAmount,
                annualRatePercent: interestRate,
                bookingDate: bookingDate,
                maturityDate: resolvedMaturity,
                compounding: compoundingFrequency,
                convention: calculationConvention
            )
        } else {
            self.projectedMaturityAmount = principalAmount
        }
        
        self.nominee = nominee?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.notes = notes
        self.statusRaw = status.rawValue
        self.parentFDId = parentFDId
        self.deductFromBankBalance = deductFromBankBalance
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
