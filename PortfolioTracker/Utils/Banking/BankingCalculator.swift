//
//  BankingCalculator.swift
//  PortfolioTracker
//
//  Precision Decimal financial calculations for Bank Accounts, Fixed Deposits,
//  Indian Financial Years (April-March), and Leap-Year Day-Count Conventions.
//

import Foundation

// MARK: - Decimal Helpers

extension Decimal {
    var doubleValue: Double {
        NSDecimalNumber(decimal: self).doubleValue
    }
    
    func rounded(scale: Int = 2, mode: NSDecimalNumber.RoundingMode = .plain) -> Decimal {
        var input = self
        var result = Decimal()
        NSDecimalRound(&result, &input, scale, mode)
        return result
    }
    
    func formattedINR(showSymbol: Bool = true) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "en_IN")
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        let number = NSDecimalNumber(decimal: self.rounded(scale: 2))
        let formatted = formatter.string(from: number) ?? String(format: "%.2f", self.doubleValue)
        return showSymbol ? "₹\(formatted)" : formatted
    }
    
    func formattedINRCompact() -> String {
        self.doubleValue.formattedCurrencyCompact(currencyCode: "INR")
    }
}

struct FDScheduledPayout: Identifiable {
    let id: String
    let periodKey: String
    let dueDate: Date
    let daysInPeriod: Int
    let projectedGrossAmount: Decimal
    let isPaid: Bool
    let matchedTransaction: FDInterestTransaction?
}

struct FDMaturityQuote {
    let principalAmount: Decimal
    let grossInterestEarned: Decimal
    let alreadyRecognizedGrossInterest: Decimal
    let unrecognizedGrossInterest: Decimal
    let tdsAmount: Decimal
    let netUnpaidInterest: Decimal
    let totalGrossMaturityAmount: Decimal
    let totalNetPayoutIfClosed: Decimal
    let elapsedDays: Int
    let effectiveAnnualRate: Decimal
    let penaltyApplied: Decimal
}

enum BankingCalculator {
    
    // MARK: - Indian Financial Year (April 1 - March 31)
    
    static func indianFYStartYear(for date: Date, calendar: Calendar = .current) -> Int {
        let comps = calendar.dateComponents([.year, .month], from: date)
        let year = comps.year ?? 2026
        let month = comps.month ?? 4
        return month >= 4 ? year : (year - 1)
    }
    
    static func indianFinancialYear(for date: Date, calendar: Calendar = .current) -> String {
        let startYear = indianFYStartYear(for: date, calendar: calendar)
        let endShort = (startYear + 1) % 100
        return String(format: "FY %d-%02d", startYear, endShort)
    }
    
    static func indianFYDateRange(startYear: Int, calendar: Calendar = .current) -> (start: Date, end: Date) {
        let startComps = DateComponents(year: startYear, month: 4, day: 1, hour: 0, minute: 0, second: 0)
        let endComps = DateComponents(year: startYear + 1, month: 3, day: 31, hour: 23, minute: 59, second: 59)
        let start = calendar.date(from: startComps) ?? Date()
        let end = calendar.date(from: endComps) ?? Date()
        return (start, end)
    }
    
    // MARK: - Leap Year & Calendar Utilities
    
    static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
    }
    
    static func daysInYear(_ year: Int) -> Int {
        isLeapYear(year) ? 366 : 365
    }
    
    static func daysBetween(_ start: Date, _ end: Date, calendar: Calendar = .current) -> Int {
        let s = calendar.startOfDay(for: start)
        let e = calendar.startOfDay(for: end)
        return calendar.dateComponents([.day], from: s, to: e).day ?? 0
    }
    
    static func calculateMaturityDate(
        bookingDate: Date,
        years: Int,
        months: Int,
        days: Int,
        calendar: Calendar = .current
    ) -> Date {
        var comps = DateComponents()
        comps.year = years
        comps.month = months
        comps.day = days
        return calendar.date(byAdding: comps, to: calendar.startOfDay(for: bookingDate)) ?? bookingDate
    }
    
    // MARK: - Bank Account Balance Ledger Reconstruction
    
    static func accountBalance(for account: BankAccount, asOf date: Date? = nil) -> Decimal {
        let txs = account.transactions.filter { tx in
            guard let cutoff = date else { return true }
            return tx.transactionDate <= cutoff
        }
        let hasOpeningTx = account.transactions.contains { $0.transactionType == .openingBalance }
        var balance = Decimal.zero
        if !hasOpeningTx {
            if let cutoff = date {
                if account.openingBalanceDate <= cutoff {
                    balance += account.openingBalance
                }
            } else {
                balance += account.openingBalance
            }
        }
        for tx in txs {
            balance += tx.signedAmount
        }
        return balance.rounded(scale: 2)
    }
    
    static func balanceHistory(for account: BankAccount, calendar: Calendar = .current) -> [(date: Date, balance: Decimal)] {
        let sorted = account.transactions.sorted {
            if $0.transactionDate == $1.transactionDate {
                return $0.createdAt < $1.createdAt
            }
            return $0.transactionDate < $1.transactionDate
        }
        let hasOpeningTx = sorted.contains { $0.transactionType == .openingBalance }

        var dailyNetDeltas: [Date: Decimal] = [:]
        if !hasOpeningTx && (account.openingBalance != .zero || sorted.isEmpty) {
            let openDay = calendar.startOfDay(for: account.openingBalanceDate)
            dailyNetDeltas[openDay, default: .zero] += account.openingBalance
        }

        for tx in sorted {
            let day = calendar.startOfDay(for: tx.transactionDate)
            dailyNetDeltas[day, default: .zero] += tx.signedAmount
        }

        let orderedDays = dailyNetDeltas.keys.sorted()
        var running = Decimal.zero
        var points: [(date: Date, balance: Decimal)] = []
        points.reserveCapacity(orderedDays.count)
        for day in orderedDays {
            running += dailyNetDeltas[day] ?? .zero
            points.append((date: day, balance: running.rounded(scale: 2)))
        }
        return points
    }
    
    // MARK: - Decimal Power Helper
    
    static func decimalPow(_ base: Decimal, exponent: Int) -> Decimal {
        guard exponent > 0 else { return Decimal(1) }
        var result = Decimal(1)
        var b = base
        var e = exponent
        while e > 0 {
            if e & 1 == 1 {
                result *= b
            }
            b *= b
            e >>= 1
        }
        return result
    }
    
    /// Fractional power using high-precision Double fallback converted back to Decimal for non-integer exponents.
    static func decimalPowFractional(_ base: Decimal, exponent: Double) -> Decimal {
        if exponent == 0 { return Decimal(1) }
        let floorExp = Int(floor(exponent))
        let fracExp = exponent - Double(floorExp)
        let intPart = decimalPow(base, exponent: max(0, floorExp))
        if abs(fracExp) < 1e-12 {
            return intPart
        }
        let fracPart = Decimal(pow(base.doubleValue, fracExp))
        return intPart * fracPart
    }
    
    // MARK: - Fixed Deposit Compounding & Valuation
    
    static func calculateCumulativeMaturity(
        principal: Decimal,
        annualRatePercent: Decimal,
        bookingDate: Date,
        maturityDate: Date,
        compounding: InterestFrequency,
        convention: FDCalculationConvention,
        calendar: Calendar = .current
    ) -> Decimal {
        guard principal > 0, annualRatePercent > 0 else { return principal.rounded(scale: 2) }
        let start = calendar.startOfDay(for: bookingDate)
        let end = calendar.startOfDay(for: maturityDate)
        let totalDays = max(0, daysBetween(start, end, calendar: calendar))
        guard totalDays > 0 else { return principal.rounded(scale: 2) }
        
        let r = annualRatePercent / Decimal(100)
        
        switch convention {
        case .simpleInterest:
            let interest = principal * r * Decimal(totalDays) / Decimal(365)
            return (principal + interest).rounded(scale: 2)
            
        case .compoundActual365:
            let n = Decimal(compounding.periodsPerYear)
            let ratePerPeriod = r / n
            let periods = Double(compounding.periodsPerYear) * (Double(totalDays) / 365.0)
            let factor = decimalPowFractional(Decimal(1) + ratePerPeriod, exponent: periods)
            return (principal * factor).rounded(scale: 2)
            
        case .compoundActualActual:
            let yearsEquivalent = yearFractionActualActual(from: start, to: end, calendar: calendar)
            let n = Decimal(compounding.periodsPerYear)
            let ratePerPeriod = r / n
            let periods = Double(compounding.periodsPerYear) * yearsEquivalent
            let factor = decimalPowFractional(Decimal(1) + ratePerPeriod, exponent: periods)
            return (principal * factor).rounded(scale: 2)
            
        case .indianQuarterly:
            // Standard Indian bank convention:
            // Compound for every completed compounding period (e.g. 3 months for quarterly) from booking date,
            // then apply simple Actual/365 interest on any remaining stub days.
            let stepMonths = compounding.monthsPerPeriod
            var cursor = start
            var completedPeriods = 0
            while let next = calendar.date(byAdding: .month, value: stepMonths, to: cursor), next <= end {
                completedPeriods += 1
                cursor = next
            }
            let n = Decimal(compounding.periodsPerYear)
            let ratePerPeriod = r / n
            let compoundedAmount = principal * decimalPow(Decimal(1) + ratePerPeriod, exponent: completedPeriods)
            let stubDays = max(0, daysBetween(cursor, end, calendar: calendar))
            if stubDays == 0 {
                return compoundedAmount.rounded(scale: 2)
            }
            let stubInterest = compoundedAmount * r * Decimal(stubDays) / Decimal(365)
            return (compoundedAmount + stubInterest).rounded(scale: 2)
        }
    }
    
    static func yearFractionActualActual(from start: Date, to end: Date, calendar: Calendar = .current) -> Double {
        let s = calendar.startOfDay(for: start)
        let e = calendar.startOfDay(for: end)
        guard e > s else { return 0.0 }
        let startYear = calendar.component(.year, from: s)
        let endYear = calendar.component(.year, from: e)
        if startYear == endYear {
            let days = daysBetween(s, e, calendar: calendar)
            return Double(days) / Double(daysInYear(startYear))
        }
        var total = 0.0
        for yr in startYear...endYear {
            let yrStart = yr == startYear ? s : (calendar.date(from: DateComponents(year: yr, month: 1, day: 1)) ?? s)
            let yrEnd = yr == endYear ? e : (calendar.date(from: DateComponents(year: yr + 1, month: 1, day: 1)) ?? e)
            let d = max(0, daysBetween(yrStart, yrEnd, calendar: calendar))
            total += Double(d) / Double(daysInYear(yr))
        }
        return total
    }
    
    static func projectedNonCumulativeTotalInterest(
        principal: Decimal,
        annualRatePercent: Decimal,
        bookingDate: Date,
        maturityDate: Date,
        convention: FDCalculationConvention,
        calendar: Calendar = .current
    ) -> Decimal {
        guard principal > 0, annualRatePercent > 0 else { return Decimal.zero }
        let totalDays = max(0, daysBetween(bookingDate, maturityDate, calendar: calendar))
        let r = annualRatePercent / Decimal(100)
        switch convention {
        case .compoundActualActual:
            let yf = Decimal(yearFractionActualActual(from: bookingDate, to: maturityDate, calendar: calendar))
            return (principal * r * yf).rounded(scale: 2)
        default:
            return (principal * r * Decimal(totalDays) / Decimal(365)).rounded(scale: 2)
        }
    }
    
    // MARK: - Recurring Deposit (RD) Valuation
    
    /// Standard Indian bank RD maturity value: compounds each monthly installment according to compounding frequency.
    static func calculateRDMaturity(
        monthlyInstallment: Decimal,
        annualRatePercent: Decimal,
        totalMonths: Int,
        compounding: InterestFrequency = .quarterly
    ) -> Decimal {
        guard monthlyInstallment > 0, totalMonths > 0 else { return Decimal.zero }
        if annualRatePercent <= 0 {
            return (monthlyInstallment * Decimal(totalMonths)).rounded(scale: 2)
        }
        let r = annualRatePercent / Decimal(100)
        let n = Decimal(compounding.periodsPerYear)
        let ratePerPeriod = r / n
        var totalMaturity = Decimal.zero
        for monthIdx in 0..<totalMonths {
            let remainingMonths = Double(totalMonths - monthIdx)
            let periods = Double(compounding.periodsPerYear) * (remainingMonths / 12.0)
            let factor = decimalPowFractional(Decimal(1) + ratePerPeriod, exponent: periods)
            totalMaturity += monthlyInstallment * factor
        }
        return totalMaturity.rounded(scale: 2)
    }
    
    /// Accrued interest on an RD up to `asOf` date based on installments actually paid so far.
    static func calculateRDAccruedInterest(
        for fd: FixedDeposit,
        asOf date: Date,
        calendar: Calendar = .current
    ) -> Decimal {
        guard let instAmt = fd.monthlyInstallment, instAmt > 0 else { return Decimal.zero }
        let paidCount = max(1, fd.installmentsPaidCount ?? 1)
        let start = calendar.startOfDay(for: fd.bookingDate)
        let evalDate = min(calendar.startOfDay(for: date), calendar.startOfDay(for: fd.maturityDate))
        guard evalDate > start else { return Decimal.zero }
        
        let r = fd.interestRate / Decimal(100)
        let n = Decimal(fd.compoundingFrequency.periodsPerYear)
        let ratePerPeriod = r / n
        var totalValue = Decimal.zero
        for i in 0..<paidCount {
            let instDate = calendar.date(byAdding: .month, value: i, to: start) ?? start
            if instDate > evalDate { continue }
            let days = max(0, daysBetween(instDate, evalDate, calendar: calendar))
            let periods = Double(fd.compoundingFrequency.periodsPerYear) * (Double(days) / 365.0)
            let factor = decimalPowFractional(Decimal(1) + ratePerPeriod, exponent: periods)
            totalValue += instAmt * factor
        }
        return max(Decimal.zero, totalValue - fd.principalAmount - fd.tdsDeductedTotal).rounded(scale: 2)
    }
    
    /// Generates periodic payout schedule for Non-Cumulative FDs (or single maturity item for Cumulative).
    static func periodicPayoutSchedule(for fd: FixedDeposit, calendar: Calendar = .current) -> [FDScheduledPayout] {
        let start = calendar.startOfDay(for: fd.bookingDate)
        let end = calendar.startOfDay(for: fd.maturityDate)
        guard end > start else { return [] }
        
        if fd.interestType == .cumulative || fd.payoutFrequency == .atMaturity {
            let gross = fd.expectedTotalInterest
            let key = "maturity-\(fd.id.uuidString)"
            let matched = fd.interestTransactions.first {
                $0.interestKind == .maturityInterest || $0.interestKind == .prematureClosureInterest || $0.schedulePeriodKey == key
            }
            return [
                FDScheduledPayout(
                    id: key,
                    periodKey: key,
                    dueDate: end,
                    daysInPeriod: max(1, daysBetween(start, end, calendar: calendar)),
                    projectedGrossAmount: gross,
                    isPaid: matched != nil,
                    matchedTransaction: matched
                )
            ]
        }
        
        let stepMonths = max(1, fd.payoutFrequency.monthsPerPeriod)
        var schedule: [FDScheduledPayout] = []
        var cursor = start
        var index = 1
        let r = fd.interestRate / Decimal(100)
        
        while cursor < end {
            let candidateNext = calendar.date(byAdding: .month, value: stepMonths, to: cursor) ?? end
            let due = min(candidateNext, end)
            let days = max(1, daysBetween(cursor, due, calendar: calendar))
            let periodKey = "period-\(index)-\(due.formatted(.iso8601.year().month().day()))"
            
            let gross: Decimal
            if candidateNext <= end {
                // Full period payout
                gross = (fd.principalAmount * r / Decimal(fd.payoutFrequency.periodsPerYear)).rounded(scale: 2)
            } else {
                // Stub period payout
                gross = (fd.principalAmount * r * Decimal(days) / Decimal(365)).rounded(scale: 2)
            }
            
            let matched = fd.interestTransactions.first { tx in
                if let txKey = tx.schedulePeriodKey, txKey == periodKey { return true }
                let diffDays = abs(daysBetween(tx.creditDate, due, calendar: calendar))
                return diffDays <= 5 && tx.creditedToBankAccount
            }
            
            schedule.append(
                FDScheduledPayout(
                    id: periodKey,
                    periodKey: periodKey,
                    dueDate: due,
                    daysInPeriod: days,
                    projectedGrossAmount: gross,
                    isPaid: matched != nil,
                    matchedTransaction: matched
                )
            )
            cursor = due
            index += 1
        }
        
        return schedule
    }
    
    static func accruedInterest(for fd: FixedDeposit, asOf date: Date = Date(), calendar: Calendar = .current) -> Decimal {
        let evalDate = min(calendar.startOfDay(for: date), calendar.startOfDay(for: fd.maturityDate))
        let start = calendar.startOfDay(for: fd.bookingDate)
        guard evalDate >= start else { return Decimal.zero }
        
        if !fd.status.isOpen {
            return fd.actualInterestEarned ?? Decimal.zero
        }
        
        if fd.isRecurringDeposit {
            return calculateRDAccruedInterest(for: fd, asOf: evalDate, calendar: calendar)
        }
        
        if fd.interestType == .cumulative {
            let accruedVal = calculateCumulativeMaturity(
                principal: fd.principalAmount,
                annualRatePercent: fd.interestRate,
                bookingDate: start,
                maturityDate: evalDate,
                compounding: fd.compoundingFrequency,
                convention: fd.calculationConvention,
                calendar: calendar
            )
            var rawInterest = max(Decimal.zero, accruedVal - fd.principalAmount)
            // If bank confirmed a custom maturity amount and we are at/past maturity, respect it.
            if let confirmed = fd.bankConfirmedMaturityAmount, confirmed > 0 {
                let totalDays = max(1, fd.totalTenureDays)
                let elapsed = min(totalDays, max(0, daysBetween(start, evalDate, calendar: calendar)))
                if elapsed == totalDays {
                    rawInterest = max(Decimal.zero, confirmed - fd.principalAmount)
                } else if fd.projectedMaturityAmount > fd.principalAmount {
                    let ratio = Decimal(elapsed) / Decimal(totalDays)
                    let confirmedTotalInt = max(Decimal.zero, confirmed - fd.principalAmount)
                    let projectedTotalInt = max(Decimal.zero, fd.projectedMaturityAmount - fd.principalAmount)
                    if projectedTotalInt > 0 {
                        rawInterest = (rawInterest * (confirmedTotalInt / projectedTotalInt)).rounded(scale: 2)
                    } else {
                        rawInterest = (confirmedTotalInt * ratio).rounded(scale: 2)
                    }
                }
            }
            return max(Decimal.zero, rawInterest - fd.tdsDeductedTotal).rounded(scale: 2)
        } else {
            // Non-cumulative: accrued unpaid interest since last paid-out interest credit
            let lastPaidDate = fd.interestTransactions
                .filter { $0.creditedToBankAccount && $0.creditDate <= evalDate }
                .map { calendar.startOfDay(for: $0.creditDate) }
                .max() ?? start
            let unpaidDays = max(0, daysBetween(lastPaidDate, evalDate, calendar: calendar))
            guard unpaidDays > 0 else { return Decimal.zero }
            let r = fd.interestRate / Decimal(100)
            return (fd.principalAmount * r * Decimal(unpaidDays) / Decimal(365)).rounded(scale: 2)
        }
    }
    
    static func currentFDValue(for fd: FixedDeposit, asOf date: Date = Date(), calendar: Calendar = .current) -> Decimal {
        guard fd.status.isOpen else {
            // If checking historical valuation prior to closure date
            if let closedAt = fd.closedAt, date < closedAt, date >= fd.bookingDate {
                return (fd.principalAmount + accruedInterestForHistorical(fd: fd, asOf: date, calendar: calendar)).rounded(scale: 2)
            }
            return Decimal.zero
        }
        if date < calendar.startOfDay(for: fd.bookingDate) {
            return Decimal.zero
        }
        return (fd.principalAmount + accruedInterest(for: fd, asOf: date, calendar: calendar)).rounded(scale: 2)
    }
    
    private static func accruedInterestForHistorical(fd: FixedDeposit, asOf date: Date, calendar: Calendar) -> Decimal {
        let evalDate = min(calendar.startOfDay(for: date), calendar.startOfDay(for: fd.maturityDate))
        let start = calendar.startOfDay(for: fd.bookingDate)
        guard evalDate > start else { return Decimal.zero }
        if fd.interestType == .cumulative {
            let val = calculateCumulativeMaturity(
                principal: fd.principalAmount,
                annualRatePercent: fd.interestRate,
                bookingDate: start,
                maturityDate: evalDate,
                compounding: fd.compoundingFrequency,
                convention: fd.calculationConvention,
                calendar: calendar
            )
            return max(Decimal.zero, val - fd.principalAmount)
        }
        return Decimal.zero
    }
    
    // MARK: - Maturity & Premature Closure Quote
    
    static func maturityQuote(
        for fd: FixedDeposit,
        asOf closureDate: Date = Date(),
        isPremature: Bool = false,
        penaltyRatePercent: Decimal = Decimal.zero,
        tdsAmount: Decimal = Decimal.zero,
        manualMaturityAmountOverride: Decimal? = nil,
        calendar: Calendar = .current
    ) -> FDMaturityQuote {
        let start = calendar.startOfDay(for: fd.bookingDate)
        let mat = calendar.startOfDay(for: fd.maturityDate)
        let effectiveEnd = isPremature ? min(calendar.startOfDay(for: closureDate), mat) : mat
        let elapsed = max(0, daysBetween(start, effectiveEnd, calendar: calendar))
        let effectiveRate = isPremature ? max(Decimal.zero, fd.interestRate - penaltyRatePercent) : fd.interestRate
        
        let alreadyRecognizedGross = fd.totalCreditedGrossInterest
        let alreadyPaidToBankGross = fd.totalPaidOutToBankGrossInterest
        
        let grossInterestEarned: Decimal
        if let overrideAmt = manualMaturityAmountOverride, overrideAmt >= fd.principalAmount {
            if fd.interestType == .cumulative || fd.isRecurringDeposit {
                grossInterestEarned = (overrideAmt - fd.principalAmount).rounded(scale: 2)
            } else {
                grossInterestEarned = ((overrideAmt - fd.principalAmount) + alreadyPaidToBankGross).rounded(scale: 2)
            }
        } else if fd.isRecurringDeposit {
            let paidCount = max(1, fd.installmentsPaidCount ?? 1)
            let instAmt = fd.monthlyInstallment ?? fd.principalAmount
            if !isPremature, let confirmed = fd.bankConfirmedMaturityAmount, confirmed >= fd.principalAmount {
                grossInterestEarned = (confirmed - fd.principalAmount).rounded(scale: 2)
            } else {
                let r = effectiveRate / Decimal(100)
                let n = Decimal(fd.compoundingFrequency.periodsPerYear)
                let ratePerPeriod = r / n
                var totalVal = Decimal.zero
                for i in 0..<paidCount {
                    let instDate = calendar.date(byAdding: .month, value: i, to: start) ?? start
                    if instDate > effectiveEnd { continue }
                    let days = max(0, daysBetween(instDate, effectiveEnd, calendar: calendar))
                    let periods = Double(fd.compoundingFrequency.periodsPerYear) * (Double(days) / 365.0)
                    totalVal += instAmt * decimalPowFractional(Decimal(1) + ratePerPeriod, exponent: periods)
                }
                grossInterestEarned = max(Decimal.zero, totalVal - fd.principalAmount).rounded(scale: 2)
            }
        } else if !isPremature, fd.interestType == .cumulative, let confirmed = fd.bankConfirmedMaturityAmount, confirmed >= fd.principalAmount {
            grossInterestEarned = (confirmed - fd.principalAmount).rounded(scale: 2)
        } else if fd.interestType == .cumulative {
            let matVal = calculateCumulativeMaturity(
                principal: fd.principalAmount,
                annualRatePercent: effectiveRate,
                bookingDate: start,
                maturityDate: effectiveEnd,
                compounding: fd.compoundingFrequency,
                convention: fd.calculationConvention,
                calendar: calendar
            )
            grossInterestEarned = max(Decimal.zero, matVal - fd.principalAmount).rounded(scale: 2)
        } else {
            let r = effectiveRate / Decimal(100)
            let computedTotal = (fd.principalAmount * r * Decimal(elapsed) / Decimal(365)).rounded(scale: 2)
            grossInterestEarned = max(computedTotal, alreadyPaidToBankGross)
        }
        
        let unrecognizedGross = max(Decimal.zero, grossInterestEarned - alreadyRecognizedGross).rounded(scale: 2)
        let unpaidGross = fd.interestType == .cumulative
            ? grossInterestEarned
            : max(Decimal.zero, grossInterestEarned - alreadyPaidToBankGross).rounded(scale: 2)
        let safeTDS = max(Decimal.zero, min(tdsAmount, unpaidGross)).rounded(scale: 2)
        let netUnpaidInterest = max(Decimal.zero, unpaidGross - safeTDS).rounded(scale: 2)
        let totalGrossMat = (fd.principalAmount + unpaidGross).rounded(scale: 2)
        let totalNetClose = (fd.principalAmount + netUnpaidInterest).rounded(scale: 2)
        
        return FDMaturityQuote(
            principalAmount: fd.principalAmount,
            grossInterestEarned: grossInterestEarned,
            alreadyRecognizedGrossInterest: alreadyRecognizedGross,
            unrecognizedGrossInterest: unrecognizedGross,
            tdsAmount: safeTDS,
            netUnpaidInterest: netUnpaidInterest,
            totalGrossMaturityAmount: totalGrossMat,
            totalNetPayoutIfClosed: totalNetClose,
            elapsedDays: elapsed,
            effectiveAnnualRate: effectiveRate,
            penaltyApplied: isPremature ? penaltyRatePercent : Decimal.zero
        )
    }
}
