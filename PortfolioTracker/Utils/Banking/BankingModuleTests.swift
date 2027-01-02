//
//  BankingModuleTests.swift
//  PortfolioTracker
//
//  Comprehensive in-memory SwiftData + calculation test suite covering
//  Bank Accounts, Fixed Deposits, Maturity/Renewal Idempotency, Indian FY,
//  Leap Years, Portfolio Net Worth Integration, and Existing Portfolio Regressions.
//

import Foundation
import SwiftData

@MainActor
final class BankingModuleTests {
    
    struct TestReport: Identifiable {
        let id = UUID()
        let name: String
        let passed: Bool
        let message: String
    }
    
    private static func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema([
            User.self, Currency.self, Category.self, Asset.self, Broker.self,
            AssetTransaction.self, AssetNote.self, SubCategory.self,
            StockValueAnalysis.self, StockDCFAnalysis.self, BuyDecisionHelper.self,
            AssetReminder.self, PortfolioSnapshot.self, CategorySnapshot.self, AssetSnapshot.self,
            BankInstitution.self, BankAccount.self, BankTransaction.self,
            FixedDeposit.self, FDInterestTransaction.self, FDMaturityInstruction.self,
            FDRenewalHistory.self, PassiveIncomeEntry.self,
            ExpenseCategory.self, ExpenseEntry.self,
            CreditCard.self, CreditCardTransaction.self
        ])
        let config = ModelConfiguration("BankingTestStore", schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [config])
    }
    
    static func runAllTests() async -> [TestReport] {
        var reports: [TestReport] = []
        reports.append(testBankAccountsDepositsWithdrawalsAndHistory())
        reports.append(testBankTransfersNeutralToNetWorthAndIncome())
        reports.append(testSavingsInterestAndTDS())
        reports.append(testCumulativeFDCompoundingAndLeapYears())
        reports.append(testNonCumulativeFDScheduleAndDuplicatePrevention())
        reports.append(testFDCreationPreservesNetWorth())
        reports.append(testFDCloseWorkflowAndIdempotency())
        reports.append(testFDRenewPrincipalOnlyWorkflow())
        reports.append(testFDRenewPrincipalAndInterestNoDoubleCount())
        reports.append(testFDManualDecisionDeferred())
        reports.append(testPrematureFDClosureWithPenalty())
        reports.append(testIndianFinancialYearBoundaries())
        reports.append(testExistingPortfolioMetricsAndFifoRegression())
        reports.append(testConsolidatedPassiveIncomeIntegration())
        reports.append(testBankConfirmedMaturityOverrideAndHistoricalNetWorth())
        reports.append(testBankCategoryMutualExclusivityWithFDAndRD())
        reports.append(testEditAndDeleteBankStatementEntries())
        reports.append(testCashInHandExpensesAndInvestmentRejection())
        reports.append(testCreditCardUpperLimitExpensesAndBillPayment())
        reports.append(testFDStatementDuplicateDeductionPreventionAndRemoval())
        reports.append(testBankTransferCounterpartyInferenceAndImportLinking())
        reports.append(testBalanceHistoryMonotonicDailySeries())
        return reports
    }
    
    // MARK: - 1. Bank Accounts, Deposits, Withdrawals & Historical Balance
    
    static func testBankAccountsDepositsWithdrawalsAndHistory() -> TestReport {
        do {
            let container = try makeInMemoryContainer()
            let ctx = container.mainContext
            let cal = Calendar.current
            let d1 = cal.date(from: DateComponents(year: 2026, month: 1, day: 1))!
            let d2 = cal.date(from: DateComponents(year: 2026, month: 1, day: 10))!
            let d3 = cal.date(from: DateComponents(year: 2026, month: 1, day: 20))!
            
            let sbi = try BankingService.createBankAccount(
                bankName: "SBI",
                nickname: "Savings",
                openingBalance: Decimal(100_000),
                openingBalanceDate: d1,
                interestRate: Decimal(string: "2.70")!,
                in: ctx
            )
            let hdfc = try BankingService.createBankAccount(
                bankName: "HDFC",
                nickname: "Salary",
                accountType: .salary,
                openingBalance: Decimal(50_000),
                openingBalanceDate: d1,
                interestRate: Decimal(string: "3.00")!,
                in: ctx
            )
            
            _ = try BankingService.recordBankTransaction(account: sbi, type: .deposit, amount: Decimal(25_000), date: d2, description: "Cash Deposit", in: ctx)
            _ = try BankingService.recordBankTransaction(account: sbi, type: .withdrawal, amount: Decimal(10_000), date: d3, description: "ATM", in: ctx)
            
            guard sbi.currentBalance == Decimal(115_000), hdfc.currentBalance == Decimal(50_000) else {
                return TestReport(name: "Bank Account Balance & Ledger", passed: false, message: "Expected SBI=115000, HDFC=50000; got \(sbi.currentBalance), \(hdfc.currentBalance)")
            }
            
            let histD2 = BankingCalculator.accountBalance(for: sbi, asOf: d2)
            guard histD2 == Decimal(125_000) else {
                return TestReport(name: "Bank Account Balance & Ledger", passed: false, message: "Historical balance on d2 expected 125000, got \(histD2)")
            }
            
            return TestReport(name: "Bank Account Balance & Ledger", passed: true, message: "Multiple accounts, deposits, withdrawals & historical reconstruction verified.")
        } catch {
            return TestReport(name: "Bank Account Balance & Ledger", passed: false, message: error.localizedDescription)
        }
    }
    
    // MARK: - 2. Inter-Account Transfers
    
    static func testBankTransfersNeutralToNetWorthAndIncome() -> TestReport {
        do {
            let container = try makeInMemoryContainer()
            let ctx = container.mainContext
            let sbi = try BankingService.createBankAccount(bankName: "SBI", nickname: "Savings", openingBalance: Decimal(200_000), in: ctx)
            let tmb = try BankingService.createBankAccount(bankName: "TMB", nickname: "FD Hub", openingBalance: Decimal(50_000), in: ctx)
            
            let netWorthBefore = BankingPortfolioIntegration.totalBankingAssetsINR(accounts: [sbi, tmb], fixedDeposits: [])
            _ = try BankingService.transferBetweenAccounts(from: sbi, to: tmb, amount: Decimal(75_000), in: ctx)
            let netWorthAfter = BankingPortfolioIntegration.totalBankingAssetsINR(accounts: [sbi, tmb], fixedDeposits: [])
            
            let incomeCount = (try? ctx.fetch(FetchDescriptor<PassiveIncomeEntry>()).count) ?? -1
            guard sbi.currentBalance == Decimal(125_000),
                  tmb.currentBalance == Decimal(125_000),
                  abs(netWorthBefore - netWorthAfter) < 0.01,
                  incomeCount == 0 else {
                return TestReport(name: "Inter-Account Transfer Integrity", passed: false, message: "Transfer altered net worth or created income unexpectedly.")
            }
            return TestReport(name: "Inter-Account Transfer Integrity", passed: true, message: "Transfer updated both balances atomically with zero net worth or income distortion.")
        } catch {
            return TestReport(name: "Inter-Account Transfer Integrity", passed: false, message: error.localizedDescription)
        }
    }
    
    // MARK: - 3. Savings Interest & TDS
    
    static func testSavingsInterestAndTDS() -> TestReport {
        do {
            let container = try makeInMemoryContainer()
            let ctx = container.mainContext
            let axis = try BankingService.createBankAccount(bankName: "Axis", nickname: "Savings", openingBalance: Decimal(100_000), in: ctx)
            
            let res = try BankingService.recordSavingsInterest(
                account: axis,
                grossInterest: Decimal(1_000),
                tdsAmount: Decimal(100),
                creditDate: Date(),
                in: ctx
            )
            
            guard axis.currentBalance == Decimal(100_900),
                  res.passiveIncome.grossAmount == Decimal(1_000),
                  res.passiveIncome.tdsAmount == Decimal(100),
                  res.passiveIncome.netAmount == Decimal(900) else {
                return TestReport(name: "Savings Interest & TDS", passed: false, message: "Expected balance 100900 and net 900.")
            }
            return TestReport(name: "Savings Interest & TDS", passed: true, message: "Savings interest credited net of TDS while preserving gross & TDS audit.")
        } catch {
            return TestReport(name: "Savings Interest & TDS", passed: false, message: error.localizedDescription)
        }
    }
    
    // MARK: - 4. Cumulative FD Compounding & Leap Year
    
    static func testCumulativeFDCompoundingAndLeapYears() -> TestReport {
        let cal = Calendar.current
        // 2024 is a leap year (366 days from 2024-01-01 to 2025-01-01)
        let book2024 = cal.date(from: DateComponents(year: 2024, month: 1, day: 1))!
        let mat2025 = BankingCalculator.calculateMaturityDate(bookingDate: book2024, years: 1, months: 0, days: 0)
        let leapDays = BankingCalculator.daysBetween(book2024, mat2025)
        
        guard BankingCalculator.isLeapYear(2024), leapDays == 366 else {
            return TestReport(name: "Cumulative FD & Leap Year", passed: false, message: "Leap year 2024 should yield 366 days, got \(leapDays)")
        }
        
        // ₹5,00,000 @ 7.00% compounded quarterly for 1 year -> 500000 * (1 + 0.0175)^4 = 535929.51
        let matVal = BankingCalculator.calculateCumulativeMaturity(
            principal: Decimal(500_000),
            annualRatePercent: Decimal(7),
            bookingDate: book2024,
            maturityDate: mat2025,
            compounding: .quarterly,
            convention: .indianQuarterly
        )
        let expected = Decimal(string: "535929.51")!
        guard abs((matVal - expected).doubleValue) < 1.0 else {
            return TestReport(name: "Cumulative FD & Leap Year", passed: false, message: "Expected ~535929.51, got \(matVal)")
        }
        return TestReport(name: "Cumulative FD & Leap Year", passed: true, message: "Leap year (366d) & quarterly compounding (₹\(matVal)) verified.")
    }
    
    // MARK: - 5. Non-Cumulative FD & Duplicate Prevention
    
    static func testNonCumulativeFDScheduleAndDuplicatePrevention() -> TestReport {
        do {
            let container = try makeInMemoryContainer()
            let ctx = container.mainContext
            let cal = Calendar.current
            let book = cal.date(from: DateComponents(year: 2026, month: 1, day: 1))!
            
            let canara = try BankingService.createBankAccount(bankName: "Canara", nickname: "Main", openingBalance: Decimal(500_000), openingBalanceDate: book, in: ctx)
            let fd = try BankingService.createFixedDeposit(
                bankAccount: canara,
                fdName: "Canara Quarterly Payout FD",
                principalAmount: Decimal(400_000),
                bookingDate: book,
                tenureYears: 1,
                interestRate: Decimal(8),
                interestType: .nonCumulative,
                payoutFrequency: .quarterly,
                in: ctx
            )
            
            let schedule = BankingCalculator.periodicPayoutSchedule(for: fd)
            guard schedule.count == 4 else {
                return TestReport(name: "Non-Cumulative FD Schedule & Duplication", passed: false, message: "Expected 4 quarterly payouts, got \(schedule.count)")
            }
            
            let first = schedule[0]
            _ = try BankingService.recordFDInterestPayout(
                fd: fd,
                grossInterest: first.projectedGrossAmount,
                creditDate: first.dueDate,
                creditToBankAccount: true,
                schedulePeriodKey: first.periodKey,
                in: ctx
            )
            
            // Attempt duplicate payout for same periodKey
            var duplicateBlocked = false
            do {
                _ = try BankingService.recordFDInterestPayout(
                    fd: fd,
                    grossInterest: first.projectedGrossAmount,
                    creditDate: first.dueDate,
                    creditToBankAccount: true,
                    schedulePeriodKey: first.periodKey,
                    in: ctx
                )
            } catch {
                duplicateBlocked = true
            }
            
            guard duplicateBlocked, canara.currentBalance == Decimal(108_000) else {
                return TestReport(name: "Non-Cumulative FD Schedule & Duplication", passed: false, message: "Duplicate not blocked or balance wrong: \(canara.currentBalance)")
            }
            return TestReport(name: "Non-Cumulative FD Schedule & Duplication", passed: true, message: "Quarterly schedule (4 payouts), bank credit, and duplicate prevention verified.")
        } catch {
            return TestReport(name: "Non-Cumulative FD Schedule & Duplication", passed: false, message: error.localizedDescription)
        }
    }
    
    // MARK: - 6. FD Creation Preserves Net Worth
    
    static func testFDCreationPreservesNetWorth() -> TestReport {
        do {
            let container = try makeInMemoryContainer()
            let ctx = container.mainContext
            let today = Date()
            let hdfc = try BankingService.createBankAccount(bankName: "HDFC", nickname: "Savings", openingBalance: Decimal(500_000), openingBalanceDate: today, in: ctx)
            
            let before = BankingPortfolioIntegration.totalBankingAssetsINR(accounts: [hdfc], fixedDeposits: [], asOf: today)
            let fd = try BankingService.createFixedDeposit(
                bankAccount: hdfc,
                principalAmount: Decimal(300_000),
                bookingDate: today,
                tenureYears: 1,
                interestRate: Decimal(7),
                in: ctx
            )
            let after = BankingPortfolioIntegration.totalBankingAssetsINR(accounts: [hdfc], fixedDeposits: [fd], asOf: today)
            
            guard hdfc.currentBalance == Decimal(200_000), abs(before - after) < 1.0 else {
                return TestReport(name: "FD Creation Net Worth Neutrality", passed: false, message: "Before=\(before), After=\(after), Balance=\(hdfc.currentBalance)")
            }
            return TestReport(name: "FD Creation Net Worth Neutrality", passed: true, message: "Net worth preserved (₹5,00,000 before & after creating ₹3,00,000 FD).")
        } catch {
            return TestReport(name: "FD Creation Net Worth Neutrality", passed: false, message: error.localizedDescription)
        }
    }
    
    // MARK: - 7. FD Close Workflow & Idempotency
    
    static func testFDCloseWorkflowAndIdempotency() -> TestReport {
        do {
            let container = try makeInMemoryContainer()
            let ctx = container.mainContext
            let cal = Calendar.current
            let book = cal.date(from: DateComponents(year: 2025, month: 1, day: 1))!
            let mat = cal.date(from: DateComponents(year: 2026, month: 1, day: 1))!
            
            let sbi = try BankingService.createBankAccount(bankName: "SBI", nickname: "Savings", openingBalance: Decimal(200_000), openingBalanceDate: book, in: ctx)
            let fd = try BankingService.createFixedDeposit(
                bankAccount: sbi,
                fdName: "SBI 1Yr FD",
                principalAmount: Decimal(100_000),
                bookingDate: book,
                tenureYears: 1,
                interestRate: Decimal(7),
                in: ctx
            )
            
            let res = try BankingService.executeFDMaturityInstruction(
                fd: fd,
                instructionType: .closeFD,
                executionDate: mat,
                in: ctx
            )
            
            // Attempt duplicate closure
            var blocked = false
            do {
                _ = try BankingService.executeFDMaturityInstruction(fd: fd, instructionType: .closeFD, executionDate: mat, in: ctx)
            } catch {
                blocked = true
            }
            
            let entries = try ctx.fetch(FetchDescriptor<PassiveIncomeEntry>())
            let expectedBal = Decimal(200_000) + res.instruction.interestAmount
            guard blocked,
                  fd.status == .closed,
                  fd.currentValuation() == Decimal.zero,
                  abs((sbi.currentBalance - expectedBal).doubleValue) < 0.01,
                  entries.count == 1,
                  entries[0].grossAmount == res.instruction.interestAmount else {
                return TestReport(name: "FD Close & Idempotency", passed: false, message: "Closure/idempotency mismatch: bal=\(sbi.currentBalance), entries=\(entries.count)")
            }
            return TestReport(name: "FD Close & Idempotency", passed: true, message: "FD closed cleanly; principal returned without income inflation; duplicate closure blocked.")
        } catch {
            return TestReport(name: "FD Close & Idempotency", passed: false, message: error.localizedDescription)
        }
    }
    
    // MARK: - 8. Renew Principal Only
    
    static func testFDRenewPrincipalOnlyWorkflow() -> TestReport {
        do {
            let container = try makeInMemoryContainer()
            let ctx = container.mainContext
            let cal = Calendar.current
            let book = cal.date(from: DateComponents(year: 2025, month: 1, day: 1))!
            let mat = cal.date(from: DateComponents(year: 2026, month: 1, day: 1))!
            
            let tmb = try BankingService.createBankAccount(bankName: "TMB", nickname: "Main", openingBalance: Decimal(500_000), openingBalanceDate: book, in: ctx)
            let fd = try BankingService.createFixedDeposit(
                bankAccount: tmb,
                fdName: "TMB FD #1",
                principalAmount: Decimal(300_000),
                bookingDate: book,
                tenureYears: 1,
                interestRate: Decimal(7),
                in: ctx
            )
            
            let res = try BankingService.executeFDMaturityInstruction(
                fd: fd,
                instructionType: .renewPrincipalOnly,
                executionDate: mat,
                newRate: Decimal(string: "7.25")!,
                newTenureYears: 2,
                in: ctx
            )
            
            guard let newFD = res.newFD,
                  fd.status == .renewed,
                  fd.renewedToFDId == newFD.id,
                  newFD.parentFDId == fd.id,
                  newFD.principalAmount == Decimal(300_000),
                  tmb.currentBalance == Decimal(200_000) + res.instruction.interestAmount,
                  !fd.renewalHistories.isEmpty else {
                return TestReport(name: "FD Renew Principal Only", passed: false, message: "Principal-only renewal verification failed.")
            }
            return TestReport(name: "FD Renew Principal Only", passed: true, message: "Original principal renewed into linked FD; interest credited to bank & logged once.")
        } catch {
            return TestReport(name: "FD Renew Principal Only", passed: false, message: error.localizedDescription)
        }
    }
    
    // MARK: - 9. Renew Principal + Interest (No Double Counting)
    
    static func testFDRenewPrincipalAndInterestNoDoubleCount() -> TestReport {
        do {
            let container = try makeInMemoryContainer()
            let ctx = container.mainContext
            let cal = Calendar.current
            let book = cal.date(from: DateComponents(year: 2025, month: 1, day: 1))!
            let mat = cal.date(from: DateComponents(year: 2026, month: 1, day: 1))!
            
            let sbi = try BankingService.createBankAccount(bankName: "SBI", nickname: "Main", openingBalance: Decimal(100_000), openingBalanceDate: book, in: ctx)
            let fd = try BankingService.createFixedDeposit(
                bankAccount: sbi,
                fdName: "SBI Compounded FD",
                principalAmount: Decimal(100_000),
                bookingDate: book,
                tenureYears: 1,
                interestRate: Decimal(7),
                in: ctx
            )
            
            let res = try BankingService.executeFDMaturityInstruction(
                fd: fd,
                instructionType: .renewPrincipalAndInterest,
                executionDate: mat,
                newRate: Decimal(string: "7.10")!,
                newTenureYears: 1,
                in: ctx
            )
            
            let allEntries = try ctx.fetch(FetchDescriptor<PassiveIncomeEntry>())
            guard let newFD = res.newFD,
                  sbi.currentBalance == Decimal.zero,
                  newFD.principalAmount == Decimal(100_000) + res.instruction.interestAmount,
                  allEntries.count == 1,
                  allEntries[0].grossAmount == res.instruction.interestAmount else {
                return TestReport(name: "FD Renew Principal + Interest", passed: false, message: "Double-count or reinvestment mismatch.")
            }
            
            let totalNetWorthAtMat = BankingPortfolioIntegration.totalBankingAssetsINR(accounts: [sbi], fixedDeposits: [fd, newFD], asOf: mat)
            guard abs(totalNetWorthAtMat - newFD.principalAmount.doubleValue) < 1.0 else {
                return TestReport(name: "FD Renew Principal + Interest", passed: false, message: "Net worth after renewal mismatch: \(totalNetWorthAtMat)")
            }
            
            return TestReport(name: "FD Renew Principal + Interest", passed: true, message: "Maturity value reinvested cleanly; interest counted once; net worth exact.")
        } catch {
            return TestReport(name: "FD Renew Principal + Interest", passed: false, message: error.localizedDescription)
        }
    }
    
    // MARK: - 10. Manual Decision Deferred
    
    static func testFDManualDecisionDeferred() -> TestReport {
        do {
            let container = try makeInMemoryContainer()
            let ctx = container.mainContext
            let sbi = try BankingService.createBankAccount(bankName: "SBI", nickname: "Main", openingBalance: Decimal(100_000), in: ctx)
            let fd = try BankingService.createFixedDeposit(bankAccount: sbi, principalAmount: Decimal(50_000), interestRate: Decimal(7), in: ctx)
            
            _ = try BankingService.executeFDMaturityInstruction(fd: fd, instructionType: .manualDecision, in: ctx)
            guard fd.status == .awaitingInstructions else {
                return TestReport(name: "FD Deferred Manual Decision", passed: false, message: "Expected awaitingInstructions, got \(fd.status.rawValue)")
            }
            return TestReport(name: "FD Deferred Manual Decision", passed: true, message: "FD moved to Awaiting Instructions without closing or creating duplicates.")
        } catch {
            return TestReport(name: "FD Deferred Manual Decision", passed: false, message: error.localizedDescription)
        }
    }
    
    // MARK: - 11. Premature FD Closure
    
    static func testPrematureFDClosureWithPenalty() -> TestReport {
        do {
            let container = try makeInMemoryContainer()
            let ctx = container.mainContext
            let cal = Calendar.current
            let book = cal.date(from: DateComponents(year: 2026, month: 1, day: 1))!
            let earlyClose = cal.date(from: DateComponents(year: 2026, month: 7, day: 2))!
            
            let hdfc = try BankingService.createBankAccount(bankName: "HDFC", nickname: "Main", openingBalance: Decimal(100_000), openingBalanceDate: book, in: ctx)
            let fd = try BankingService.createFixedDeposit(bankAccount: hdfc, principalAmount: Decimal(100_000), bookingDate: book, tenureYears: 2, interestRate: Decimal(7), in: ctx)
            
            let res = try BankingService.executeFDMaturityInstruction(
                fd: fd,
                instructionType: .closeFD,
                executionDate: earlyClose,
                isPremature: true,
                penaltyRatePercent: Decimal(1),
                tdsAmount: Decimal(100),
                in: ctx
            )
            
            guard fd.status == .prematurelyClosed,
                  res.instruction.isPremature,
                  res.instruction.penaltyApplied == Decimal(1),
                  res.instruction.tdsAmount == Decimal(100),
                  hdfc.currentBalance == res.instruction.amountCreditedToBank else {
                return TestReport(name: "Premature FD Closure", passed: false, message: "Premature closure calculation mismatch.")
            }
            return TestReport(name: "Premature FD Closure", passed: true, message: "Premature closure applied 1% penalty & ₹100 TDS accurately.")
        } catch {
            return TestReport(name: "Premature FD Closure", passed: false, message: error.localizedDescription)
        }
    }
    
    // MARK: - 12. Indian Financial Year Boundaries
    
    static func testIndianFinancialYearBoundaries() -> TestReport {
        let cal = Calendar.current
        let mar31 = cal.date(from: DateComponents(year: 2026, month: 3, day: 31))!
        let apr01 = cal.date(from: DateComponents(year: 2026, month: 4, day: 1))!
        
        let fyMar = BankingCalculator.indianFinancialYear(for: mar31)
        let fyApr = BankingCalculator.indianFinancialYear(for: apr01)
        
        guard fyMar == "FY 2025-26", fyApr == "FY 2026-27" else {
            return TestReport(name: "Indian FY Boundaries", passed: false, message: "Expected FY 2025-26 / FY 2026-27, got \(fyMar) / \(fyApr)")
        }
        return TestReport(name: "Indian FY Boundaries", passed: true, message: "Mar 31 -> \(fyMar), Apr 1 -> \(fyApr) verified.")
    }
    
    // MARK: - 13. Existing PortfolioMetrics / FIFO / XIRR Regression
    
    static func testExistingPortfolioMetricsAndFifoRegression() -> TestReport {
        do {
            let container = try makeInMemoryContainer()
            let ctx = container.mainContext
            let cal = Calendar.current
            
            let equityCat = Category(name: "Indian Equity", currencyCode: "INR")
            ctx.insert(equityCat)
            let stock = Asset(name: "ITC LTD", currentPrice: 450, category: equityCat, ticker: "ITC.NS")
            ctx.insert(stock)
            
            let d1 = cal.date(from: DateComponents(year: 2025, month: 1, day: 1))!
            let d2 = cal.date(from: DateComponents(year: 2025, month: 6, day: 1))!
            let d3 = cal.date(from: DateComponents(year: 2026, month: 1, day: 1))!
            
            let buy = AssetTransaction(type: .buy, units: 100, pricePerUnit: 400, date: d1, asset: stock)
            let div = AssetTransaction(type: .dividend, units: 0, pricePerUnit: 1000, date: d2, asset: stock)
            let sell = AssetTransaction(type: .sell, units: 20, pricePerUnit: 440, date: d3, asset: stock)
            ctx.insert(buy)
            ctx.insert(div)
            ctx.insert(sell)
            stock.transactions.append(contentsOf: [buy, div, sell])
            
            let units = PortfolioMetrics.totalUnits(for: stock)
            let invested = PortfolioMetrics.investedValue(for: stock)
            let currentVal = PortfolioMetrics.currentValue(for: stock)
            let xirr = PortfolioMetrics.xirr(for: stock, mode: .lifetime, valuationDate: d3)
            
            guard abs(units - 80.0) < 0.001,
                  abs(invested - 32_000.0) < 0.01,
                  abs(currentVal - 36_000.0) < 0.01,
                  xirr != nil else {
                return TestReport(name: "Existing Portfolio Regression", passed: false, message: "Units=\(units), Inv=\(invested), Cur=\(currentVal), XIRR=\(String(describing: xirr))")
            }
            return TestReport(name: "Existing Portfolio Regression", passed: true, message: "Existing FIFO, Dividends, Valuation & XIRR calculations intact.")
        } catch {
            return TestReport(name: "Existing Portfolio Regression", passed: false, message: error.localizedDescription)
        }
    }
    
    // MARK: - 14. Consolidated Passive Income Integration (No Double Counting)
    
    static func testConsolidatedPassiveIncomeIntegration() -> TestReport {
        do {
            let container = try makeInMemoryContainer()
            let ctx = container.mainContext
            
            let sbi = try BankingService.createBankAccount(bankName: "SBI", nickname: "Savings", openingBalance: Decimal(100_000), in: ctx)
            _ = try BankingService.recordSavingsInterest(account: sbi, grossInterest: Decimal(1_200), tdsAmount: Decimal(0), creditDate: Date(), in: ctx)
            
            let stockCat = Category(name: "Indian Equity", currencyCode: "INR")
            let bondCat = Category(name: "Bonds", currencyCode: "INR")
            let reitCat = Category(name: "REITs", currencyCode: "INR")
            ctx.insert(stockCat)
            ctx.insert(bondCat)
            ctx.insert(reitCat)
            
            let stock = Asset(name: "TCS", currentPrice: 3500, category: stockCat)
            let bond = Asset(name: "IRFC Bond", currentPrice: 1000, category: bondCat)
            let reit = Asset(name: "Embassy REIT", currentPrice: 350, category: reitCat)
            ctx.insert(stock)
            ctx.insert(bond)
            ctx.insert(reit)
            
            let divTx = AssetTransaction(type: .dividend, rawType: "DIVIDEND", units: 0, pricePerUnit: 2500, date: Date(), asset: stock)
            let bondTx = AssetTransaction(type: .dividend, rawType: "COUPON", units: 0, pricePerUnit: 1800, date: Date(), asset: bond)
            let reitTx = AssetTransaction(type: .dividend, rawType: "DIVIDEND", units: 0, pricePerUnit: 900, date: Date(), asset: reit)
            ctx.insert(divTx)
            ctx.insert(bondTx)
            ctx.insert(reitTx)
            stock.transactions.append(divTx)
            bond.transactions.append(bondTx)
            reit.transactions.append(reitTx)
            
            let bankEntries = try ctx.fetch(FetchDescriptor<PassiveIncomeEntry>())
            let assetTxs = try ctx.fetch(FetchDescriptor<AssetTransaction>())
            let records = BankingPortfolioIntegration.consolidatedIncomeRecords(
                bankEntries: bankEntries,
                assetTransactions: assetTxs,
                currencies: []
            )
            
            let total = records.reduce(0.0) { $0 + $1.grossAmountINR }
            let bankSum = records.filter { $0.category == .bankSavingsInterest }.reduce(0.0) { $0 + $1.grossAmountINR }
            let divSum = records.filter { $0.category == .dividendIncome }.reduce(0.0) { $0 + $1.grossAmountINR }
            let bondSum = records.filter { $0.category == .bondInterest }.reduce(0.0) { $0 + $1.grossAmountINR }
            let reitSum = records.filter { $0.category == .reitDistributions }.reduce(0.0) { $0 + $1.grossAmountINR }
            
            guard records.count == 4,
                  abs(total - 6400.0) < 0.01,
                  abs(bankSum - 1200.0) < 0.01,
                  abs(divSum - 2500.0) < 0.01,
                  abs(bondSum - 1800.0) < 0.01,
                  abs(reitSum - 900.0) < 0.01 else {
                return TestReport(name: "Consolidated Passive Income", passed: false, message: "Counts=\(records.count), Total=\(total)")
            }
            return TestReport(name: "Consolidated Passive Income", passed: true, message: "Bank savings (₹1200), dividends (₹2500), bond coupon (₹1800), REIT (₹900) aggregated without duplication.")
        } catch {
            return TestReport(name: "Consolidated Passive Income", passed: false, message: error.localizedDescription)
        }
    }
    
    // MARK: - 15. Bank-Confirmed Maturity Override & Historical Net Worth
    
    static func testBankConfirmedMaturityOverrideAndHistoricalNetWorth() -> TestReport {
        do {
            let container = try makeInMemoryContainer()
            let ctx = container.mainContext
            let cal = Calendar.current
            let d0 = cal.date(from: DateComponents(year: 2025, month: 1, day: 1))!
            let d1 = cal.date(from: DateComponents(year: 2025, month: 6, day: 1))!
            let d2 = cal.date(from: DateComponents(year: 2026, month: 1, day: 1))!
            
            let acc = try BankingService.createBankAccount(bankName: "Axis", nickname: "Savings", openingBalance: Decimal(200_000), openingBalanceDate: d0, in: ctx)
            let fd = try BankingService.createFixedDeposit(
                bankAccount: acc,
                principalAmount: Decimal(100_000),
                bookingDate: d1,
                tenureYears: 1,
                interestRate: Decimal(7),
                bankConfirmedMaturityAmount: Decimal(107_200),
                in: ctx
            )
            
            let nwBeforeFD = BankingPortfolioIntegration.totalBankingAssetsINR(accounts: [acc], fixedDeposits: [fd], asOf: d0)
            let nwMid = BankingPortfolioIntegration.totalBankingAssetsINR(accounts: [acc], fixedDeposits: [fd], asOf: d2)
            
            guard abs(nwBeforeFD - 200_000.0) < 0.01,
                  nwMid > 200_000.0,
                  fd.effectiveExpectedMaturityAmount == Decimal(107_200) else {
                return TestReport(name: "Bank-Confirmed Override & Historical NW", passed: false, message: "nwBefore=\(nwBeforeFD), nwMid=\(nwMid), mat=\(fd.effectiveExpectedMaturityAmount)")
            }
            return TestReport(name: "Bank-Confirmed Override & Historical NW", passed: true, message: "Historical net worth before/during FD and bank-confirmed maturity override verified.")
        } catch {
            return TestReport(name: "Bank-Confirmed Override & Historical NW", passed: false, message: error.localizedDescription)
        }
    }
    
    // MARK: - 16. Bank Category Flag (Mutually Exclusive of Equity) + Banks + FD/RD
    
    static func testBankCategoryMutualExclusivityWithFDAndRD() -> TestReport {
        do {
            let container = try makeInMemoryContainer()
            let ctx = container.mainContext
            
            // Mutual exclusivity check
            let cat = Category(name: "My Banks", currencyCode: "INR", isIndividualEquity: true, isBank: true)
            ctx.insert(cat)
            guard cat.isBankCategory == true, (cat.isIndividualEquity ?? false) == false else {
                return TestReport(name: "Bank Category + FD/RD", passed: false, message: "init mutual exclusivity failed")
            }
            cat.isEquityCategory = true
            guard cat.isEquityCategory == true, cat.isBankCategory == false else {
                return TestReport(name: "Bank Category + FD/RD", passed: false, message: "switching to equity did not clear isBank")
            }
            cat.isBankCategory = true
            guard cat.isBankCategory == true, (cat.isIndividualEquity ?? false) == false else {
                return TestReport(name: "Bank Category + FD/RD", passed: false, message: "switching to bank did not clear isIndividualEquity")
            }
            
            // Add bank with balance under bank category
            let sbi = try BankingService.createBankAccount(
                bankName: "SBI",
                nickname: "Savings",
                category: cat,
                openingBalance: Decimal(150_000),
                in: ctx
            )
            
            // Add FD under bank
            let fd = try BankingService.createFixedDeposit(
                bankAccount: sbi,
                fdName: "SBI 1-Yr FD",
                depositKind: .fixedDeposit,
                principalAmount: Decimal(50_000),
                interestRate: Decimal(7),
                in: ctx
            )
            
            // Add RD under same bank (₹10,000/mo, 12 months, 1st installment paid)
            let rd = try BankingService.createFixedDeposit(
                bankAccount: sbi,
                fdName: "SBI 1-Yr RD",
                depositKind: .recurringDeposit,
                monthlyInstallment: Decimal(10_000),
                totalInstallmentsCount: 12,
                installmentsPaidCount: 1,
                principalAmount: Decimal(10_000),
                tenureYears: 1,
                tenureMonths: 0,
                interestRate: Decimal(string: "6.5")!,
                in: ctx
            )
            
            // Pay 2nd RD installment
            _ = try BankingService.recordRDInstallment(rd: rd, debitFromBankBalance: true, in: ctx)
            
            guard sbi.category?.persistentModelID == cat.persistentModelID,
                  sbi.currentBalance == Decimal(80_000), // 150k - 50k FD - 10k RD#1 - 10k RD#2
                  rd.principalAmount == Decimal(20_000),
                  rd.installmentsPaidCount == 2,
                  fd.depositKind == .fixedDeposit,
                  rd.depositKind == .recurringDeposit,
                  rd.effectiveExpectedMaturityAmount > Decimal(120_000) else {
                return TestReport(name: "Bank Category + FD/RD", passed: false, message: "Bal=\(sbi.currentBalance), RD prin=\(rd.principalAmount), RD mat=\(rd.effectiveExpectedMaturityAmount)")
            }
            
            return TestReport(name: "Bank Category + FD/RD", passed: true, message: "Bank/Equity mutual exclusivity, Bank Category linking, FD & RD (₹80k bal + ₹50k FD + ₹20k RD) verified.")
        } catch {
            return TestReport(name: "Bank Category + FD/RD", passed: false, message: error.localizedDescription)
        }
    }
    
    // MARK: - 17. Edit & Delete Bank Account Statement Entries
    
    static func testEditAndDeleteBankStatementEntries() -> TestReport {
        do {
            let container = try makeInMemoryContainer()
            let ctx = container.mainContext
            
            let sbi = try BankingService.createBankAccount(bankName: "SBI", nickname: "Savings", openingBalance: Decimal(100_000), in: ctx)
            let hdfc = try BankingService.createBankAccount(bankName: "HDFC", nickname: "Salary", openingBalance: Decimal(50_000), in: ctx)
            
            let dep = try BankingService.recordBankTransaction(account: sbi, type: .deposit, amount: Decimal(10_000), description: "Bonus", in: ctx)
            let transfer = try BankingService.transferBetweenAccounts(from: sbi, to: hdfc, amount: Decimal(20_000), in: ctx)
            let interest = try BankingService.recordSavingsInterest(account: sbi, grossInterest: Decimal(1_000), tdsAmount: Decimal(100), in: ctx)
            
            // Edit deposit 10k -> 15k
            try BankingService.updateBankTransaction(dep, amount: Decimal(15_000), date: Date(), description: "Updated Bonus", referenceNumber: "UTR1", notes: nil, in: ctx)
            // Edit transfer 20k -> 25k (syncs both sides)
            try BankingService.updateBankTransaction(transfer.debit, amount: Decimal(25_000), date: Date(), description: transfer.debit.txDescription, referenceNumber: nil, notes: nil, in: ctx)
            // Edit interest 1000 gross / 200 TDS -> net 800
            try BankingService.updateBankTransaction(interest.transaction, amount: Decimal(1_000), date: Date(), description: interest.transaction.txDescription, referenceNumber: nil, notes: nil, tdsAmount: Decimal(200), in: ctx)
            
            // Expected SBI: 100k + 15k - 25k + 800 = 90,800; HDFC: 50k + 25k = 75,000
            guard sbi.currentBalance == Decimal(90_800),
                  hdfc.currentBalance == Decimal(75_000),
                  interest.passiveIncome.tdsAmount == Decimal(200),
                  interest.passiveIncome.netAmount == Decimal(800) else {
                return TestReport(name: "Edit & Delete Statement Entries", passed: false, message: "Edit sync failed: SBI=\(sbi.currentBalance), HDFC=\(hdfc.currentBalance)")
            }
            
            // Delete transfer (removes both sides) & delete interest (removes PassiveIncomeEntry)
            try BankingService.deleteBankTransaction(transfer.debit, in: ctx)
            try BankingService.deleteBankTransaction(interest.transaction, in: ctx)
            
            let remainingIncome = (try? ctx.fetch(FetchDescriptor<PassiveIncomeEntry>()).count) ?? -1
            guard sbi.currentBalance == Decimal(115_000),
                  hdfc.currentBalance == Decimal(50_000),
                  remainingIncome == 0 else {
                return TestReport(name: "Edit & Delete Statement Entries", passed: false, message: "Delete sync failed: SBI=\(sbi.currentBalance), HDFC=\(hdfc.currentBalance), income=\(remainingIncome)")
            }
            
            return TestReport(name: "Edit & Delete Statement Entries", passed: true, message: "Statement edit & delete verified across deposits, paired transfers & linked interest income.")
        } catch {
            return TestReport(name: "Edit & Delete Statement Entries", passed: false, message: error.localizedDescription)
        }
    }
    
    // MARK: - 18. Cash in Hand, Optional Expenses & Investment Flow Guard
    
    static func testCashInHandExpensesAndInvestmentRejection() -> TestReport {
        do {
            let container = try makeInMemoryContainer()
            let ctx = container.mainContext
            let dec2026 = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 6))!
            
            let bankCat = Category(name: "Bank", currencyCode: "INR", isBank: true)
            ctx.insert(bankCat)
            let cash = try BankingService.ensureDefaultCashInHandAccount(for: bankCat, in: ctx)
            let sbi = try BankingService.createBankAccount(bankName: "SBI", nickname: "Savings", category: bankCat, openingBalance: Decimal(50_000), openingBalanceDate: dec2026, in: ctx)
            
            let groceries = try BankingService.createExpenseCategory(name: "Groceries", monthlyBudget: Decimal(10_000), in: ctx)
            
            // 1. Withdraw ₹10,000 from SBI to Cash in Hand
            _ = try BankingService.withdrawCashToHand(from: sbi, amount: Decimal(10_000), date: dec2026, in: ctx)
            guard sbi.currentBalance == Decimal(40_000), cash.currentBalance == Decimal(10_000) else {
                return TestReport(name: "Cash in Hand & Expenses", passed: false, message: "Cash withdrawal failed: SBI=\(sbi.currentBalance), Cash=\(cash.currentBalance)")
            }
            
            // 2. Spend ₹2,500 from Cash in Hand (linked expense) + ₹1,500 from SBI (linked expense) + ₹500 unlinked debit
            _ = try BankingService.recordBankTransaction(account: cash, type: .cashSpend, amount: Decimal(2_500), date: dec2026, description: "Vegetables", expenseCategory: groceries, linkAsExpense: true, in: ctx)
            _ = try BankingService.recordBankTransaction(account: sbi, type: .withdrawal, amount: Decimal(1_500), date: dec2026, description: "Electricity", expenseCategory: groceries, linkAsExpense: true, in: ctx)
            _ = try BankingService.recordBankTransaction(account: sbi, type: .withdrawal, amount: Decimal(500), date: dec2026, description: "Misc Debit", linkAsExpense: false, in: ctx)
            
            // 3. Investment Outflow & Redemption must reject expense linking
            var invBlocked = false
            do {
                _ = try BankingService.recordBankTransaction(account: sbi, type: .investmentOutflow, amount: Decimal(5_000), date: dec2026, description: "SIP", expenseCategory: groceries, linkAsExpense: true, in: ctx)
            } catch {
                invBlocked = true
            }
            _ = try BankingService.recordBankTransaction(account: sbi, type: .investmentOutflow, amount: Decimal(5_000), date: dec2026, description: "MF SIP", in: ctx)
            _ = try BankingService.recordBankTransaction(account: sbi, type: .investmentRedemption, amount: Decimal(2_000), date: dec2026, description: "MF Redeem", in: ctx)
            
            let allExp = try ctx.fetch(FetchDescriptor<ExpenseEntry>())
            let decSpend = BankingPortfolioIntegration.totalExpenseAmount(BankingPortfolioIntegration.monthlyExpenses(entries: allExp, year: 2026, month: 12))
            let yrSpend = BankingPortfolioIntegration.totalExpenseAmount(BankingPortfolioIntegration.yearlyExpenses(entries: allExp, year: 2026))
            let dec10Y = BankingPortfolioIntegration.totalExpenseAmount(BankingPortfolioIntegration.decadelyExpenses(entries: allExp, startYear: 2026))
            
            guard invBlocked,
                  cash.currentBalance == Decimal(7_500),
                  sbi.currentBalance == Decimal(35_000), // 40k - 1.5k - 0.5k - 5k + 2k
                  decSpend == Decimal(4_000),
                  yrSpend == Decimal(4_000),
                  dec10Y == Decimal(4_000) else {
                return TestReport(name: "Cash in Hand & Expenses", passed: false, message: "Spend/Balance mismatch: cash=\(cash.currentBalance), sbi=\(sbi.currentBalance), spend=\(decSpend)")
            }
            return TestReport(name: "Cash in Hand & Expenses", passed: true, message: "Cash in Hand (₹7.5k), optional expenses (₹4k Dec/Yr/10Y) & investment flow exclusion verified.")
        } catch {
            return TestReport(name: "Cash in Hand & Expenses", passed: false, message: error.localizedDescription)
        }
    }
    
    // MARK: - 19. Credit Card Upper Limit, Expense Marking & Bill Payment
    
    static func testCreditCardUpperLimitExpensesAndBillPayment() -> TestReport {
        do {
            let container = try makeInMemoryContainer()
            let ctx = container.mainContext
            let dec2026 = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 6))!
            
            let hdfc = try BankingService.createBankAccount(bankName: "HDFC", nickname: "Savings", openingBalance: Decimal(100_000), openingBalanceDate: dec2026, in: ctx)
            let card = try BankingService.createCreditCard(bankAccount: hdfc, cardName: "Millennia", lastFourDigits: "4321", creditLimit: Decimal(50_000), in: ctx)
            let shopping = try BankingService.createExpenseCategory(name: "Shopping", in: ctx)
            
            // Limit enforcement: ₹60k > ₹50k limit must fail
            var limitEnforced = false
            do {
                _ = try BankingService.recordCreditCardTransaction(card: card, type: .purchase, amount: Decimal(60_000), date: dec2026, description: "Laptop", markAsExpense: true, expenseCategory: shopping, in: ctx)
            } catch {
                limitEnforced = true
            }
            
            // Spend ₹8,000 marked as expense
            _ = try BankingService.recordCreditCardTransaction(card: card, type: .purchase, amount: Decimal(8_000), date: dec2026, description: "Shoes", merchant: "Nike", markAsExpense: true, expenseCategory: shopping, in: ctx)
            
            let nwBeforePay = BankingPortfolioIntegration.totalBankingAssetsINR(accounts: [hdfc], fixedDeposits: [], creditCards: [card])
            // Pay ₹8,000 bill from HDFC
            _ = try BankingService.payCreditCardBill(card: card, fromBankAccount: hdfc, amount: Decimal(8_000), date: dec2026, in: ctx)
            let nwAfterPay = BankingPortfolioIntegration.totalBankingAssetsINR(accounts: [hdfc], fixedDeposits: [], creditCards: [card])
            
            let allExp = try ctx.fetch(FetchDescriptor<ExpenseEntry>())
            let totalExp = BankingPortfolioIntegration.totalExpenseAmount(allExp)
            
            guard limitEnforced,
                  hdfc.currentBalance == Decimal(92_000),
                  card.currentOutstanding == Decimal.zero,
                  abs(nwBeforePay - 92_000.0) < 0.01,
                  abs(nwAfterPay - 92_000.0) < 0.01,
                  allExp.count == 1,
                  totalExp == Decimal(8_000) else {
                return TestReport(name: "Credit Card Limit & Bill Pay", passed: false, message: "Limit=\(limitEnforced), Bal=\(hdfc.currentBalance), Dues=\(card.currentOutstanding), Exp=\(totalExp)")
            }
            return TestReport(name: "Credit Card Limit & Bill Pay", passed: true, message: "Credit card ₹50k upper limit, ₹8k expense marking, bill settlement & Net Worth neutrality verified.")
        } catch {
            return TestReport(name: "Credit Card Limit & Bill Pay", passed: false, message: error.localizedDescription)
        }
    }

    // MARK: - 20. FD Statement Duplicate Deduction Detection & Removal

    static func testFDStatementDuplicateDeductionPreventionAndRemoval() -> TestReport {
        do {
            let container = try makeInMemoryContainer()
            let ctx = container.mainContext
            let cal = Calendar.current
            let dStmt = cal.date(from: DateComponents(year: 2026, month: 12, day: 5))!
            let dFD = cal.date(from: DateComponents(year: 2026, month: 12, day: 6))!

            let canara = try BankingService.createBankAccount(
                bankName: "Canara",
                nickname: "Savings",
                openingBalance: Decimal(100_000),
                openingBalanceDate: dStmt,
                in: ctx
            )

            // 1. Imported bank statement already debited ₹25,000 for FD
            _ = try BankingService.recordBankTransaction(
                account: canara,
                type: .investmentOutflow,
                amount: Decimal(25_000),
                date: dStmt,
                description: "Initial payment into fixed deposit",
                in: ctx
            )

            let matches = BankingService.matchingUnlinkedFDCreationDebits(
                forAccount: canara,
                amount: Decimal(25_000),
                aroundDate: dFD
            )
            guard matches.count == 1 else {
                return TestReport(name: "FD Duplicate Debit Guard", passed: false, message: "Expected 1 matching statement debit, got \(matches.count)")
            }

            // 2. If FD was mistakenly created with deductFromBankBalance = true, balance drops to ₹50,000
            let fd = try BankingService.createFixedDeposit(
                bankAccount: canara,
                fdName: "Canara FD",
                principalAmount: Decimal(25_000),
                bookingDate: dFD,
                tenureYears: 1,
                interestRate: Decimal(7),
                deductFromBankBalance: true,
                in: ctx
            )
            guard canara.currentBalance == Decimal(50_000) else {
                return TestReport(name: "FD Duplicate Debit Guard", passed: false, message: "Expected ₹50,000 after double debit, got \(canara.currentBalance)")
            }

            // 3. Removing duplicate FD Creation debit restores balance cleanly to ₹75,000
            let removed = try BankingService.removeFDCreationBankDebit(for: fd, in: ctx)
            guard removed == 1, !fd.deductFromBankBalance, canara.currentBalance == Decimal(75_000) else {
                return TestReport(name: "FD Duplicate Debit Guard", passed: false, message: "Expected 1 removed debit and ₹75,000 balance, got removed=\(removed), bal=\(canara.currentBalance)")
            }

            // 4. Reverse order: FD created first -> subsequent statement import flags Dec 5 debit as shifted duplicate
            let fd2 = try BankingService.createFixedDeposit(
                bankAccount: canara,
                fdName: "Canara FD #2",
                principalAmount: Decimal(10_000),
                bookingDate: dFD,
                tenureYears: 1,
                interestRate: Decimal(7),
                deductFromBankBalance: true,
                in: ctx
            )
            var importRow = ParsedBankImportRow(rowIndex: 2, rawData: [])
            importRow.date = dStmt
            importRow.transactionType = .investmentOutflow
            importRow.entrySide = .debit
            importRow.amount = Decimal(10_000)
            importRow.descriptionText = "TD INITIAL PAYIN fixed deposit"
            let checked = BankStatementImportEngine.detectDuplicates(rows: [importRow], existingTransactions: canara.transactions)
            guard checked.first?.duplicateStatus.isDuplicate == true, fd2.deductFromBankBalance else {
                return TestReport(name: "FD Duplicate Debit Guard", passed: false, message: "Expected shifted duplicate flag for FD statement debit.")
            }

            return TestReport(name: "FD Duplicate Debit Guard", passed: true, message: "Existing FD statement debit detection, auto-debit removal, and reverse import duplicate detection verified.")
        } catch {
            return TestReport(name: "FD Duplicate Debit Guard", passed: false, message: error.localizedDescription)
        }
    }

    // MARK: - 21. Bank Transfer Counterparty Inference & Cross-Bank Linking

    static func testBankTransferCounterpartyInferenceAndImportLinking() -> TestReport {
        do {
            let container = try makeInMemoryContainer()
            let ctx = container.mainContext
            let cal = Calendar.current
            let d1 = cal.date(from: DateComponents(year: 2026, month: 12, day: 16))!
            let d2 = cal.date(from: DateComponents(year: 2026, month: 12, day: 26))!
            let d3 = cal.date(from: DateComponents(year: 2026, month: 12, day: 27))!

            let axis = try BankingService.createBankAccount(bankName: "Axis", nickname: "Salary Account", openingBalance: Decimal(100_000), openingBalanceDate: d1, in: ctx)
            let canara = try BankingService.createBankAccount(bankName: "Canara", nickname: "Savings", openingBalance: Decimal(50_000), openingBalanceDate: d1, in: ctx)
            let sbi = try BankingService.createBankAccount(bankName: "SBI", nickname: "Shopping", openingBalance: Decimal(20_000), openingBalanceDate: d1, in: ctx)

            // 1. Inferred counterparty from description matches Axis, excludes unknown IPPB
            let inferredAxis = BankStatementImportEngine.inferCounterpartyAccount(
                description: "Transfer from own Axis Bank account",
                currentAccountId: canara.id,
                otherAccounts: [axis, canara, sbi]
            )
            let inferredExternal = BankStatementImportEngine.inferCounterpartyAccount(
                description: "Transfer from Hewitt Vijayan (India Post Payments Bank)",
                currentAccountId: canara.id,
                otherAccounts: [axis, canara, sbi]
            )
            guard inferredAxis?.id == axis.id, inferredExternal == nil else {
                return TestReport(name: "Bank Transfer Counterparty & Linking", passed: false, message: "Counterparty inference mismatch.")
            }

            // 2. Unlinked Axis transfer out matches imported Canara transfer in cleanly without double debit
            let axisOut = try BankingService.recordBankTransaction(
                account: axis,
                type: .bankTransferOut,
                amount: Decimal(30_000),
                date: d1,
                description: "Transfer to Canara Bank account",
                in: ctx
            )
            let canaraIn = try BankingService.recordBankTransaction(
                account: canara,
                type: .bankTransferIn,
                amount: Decimal(30_000),
                date: d1,
                description: "Transfer from Axis Bank",
                in: ctx
            )
            try BankingService.applyTransferLinkage(
                for: canaraIn,
                counterparty: axis,
                isTransferOut: false,
                existingUnlinkedPeer: axisOut,
                in: ctx
            )
            guard axis.currentBalance == Decimal(70_000),
                  canara.currentBalance == Decimal(80_000),
                  axis.transactions.count == 1,
                  canaraIn.transferGroupId != nil,
                  canaraIn.transferGroupId == axisOut.transferGroupId else {
                return TestReport(name: "Bank Transfer Counterparty & Linking", passed: false, message: "Transfer linkage altered balances or duplicated entry.")
            }

            // 3. Date-shifted duplicate detection across differing transfer descriptions
            _ = try BankingService.transferBetweenAccounts(from: canara, to: sbi, amount: Decimal(6_500), date: d3, in: ctx)
            var sbiCsvRow = ParsedBankImportRow(rowIndex: 2, rawData: [])
            sbiCsvRow.date = d2
            sbiCsvRow.transactionType = .bankTransferOut
            sbiCsvRow.entrySide = .debit
            sbiCsvRow.amount = Decimal(6_500)
            sbiCsvRow.descriptionText = "Transfer to own SBI account"
            let checked = BankStatementImportEngine.detectDuplicates(rows: [sbiCsvRow], existingTransactions: canara.transactions)
            guard checked.first?.duplicateStatus.isDuplicate == true else {
                return TestReport(name: "Bank Transfer Counterparty & Linking", passed: false, message: "Expected shifted transfer duplicate match across SBI descriptions.")
            }

            return TestReport(name: "Bank Transfer Counterparty & Linking", passed: true, message: "Counterparty bank inference, external bank exclusion, unlinked peer pairing, and shifted transfer duplicate check verified.")
        } catch {
            return TestReport(name: "Bank Transfer Counterparty & Linking", passed: false, message: error.localizedDescription)
        }
    }

    // MARK: - 22. Balance History Monotonic Daily Closing Series

    static func testBalanceHistoryMonotonicDailySeries() -> TestReport {
        do {
            let container = try makeInMemoryContainer()
            let ctx = container.mainContext
            let cal = Calendar.current
            let dNov30 = cal.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 16, minute: 0))!
            let dDec06 = cal.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 13, minute: 0))!
            let dDec12Midnight = cal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 0, minute: 0))!
            let dDec12Morning = cal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 7, minute: 20))!

            // Account created on Dec 6 with ₹0 opening balance, then backdated Nov 30 & same-day Dec 12 entries
            let acc = try BankingService.createBankAccount(
                bankName: "SBI",
                nickname: "Shopping",
                openingBalance: Decimal.zero,
                openingBalanceDate: dDec06,
                in: ctx
            )
            _ = try BankingService.recordBankTransaction(account: acc, type: .adjustment, amount: Decimal(5_000), date: dNov30, description: "Prior balance", in: ctx)
            _ = try BankingService.recordBankTransaction(account: acc, type: .upiTransfer, amount: Decimal(20_000), date: dDec12Midnight, description: "UPI spend", in: ctx)
            _ = try BankingService.recordBankTransaction(account: acc, type: .bankTransferIn, amount: Decimal(25_000), date: dDec12Morning, description: "Transfer in", in: ctx)

            let history = BankingCalculator.balanceHistory(for: acc, calendar: cal)
            let strictlyIncreasing = zip(history, history.dropFirst()).allSatisfy { $0.date < $1.date }
            guard history.count == 2,
                  strictlyIncreasing,
                  history[0].balance == Decimal(5_000),
                  history[1].balance == Decimal(10_000) else {
                return TestReport(name: "Balance History Monotonic Daily Series", passed: false, message: "Expected 2 daily points (5000, 10000), got \(history)")
            }
            return TestReport(name: "Balance History Monotonic Daily Series", passed: true, message: "Backdated & same-day transactions aggregate into strictly monotonic daily closing balances.")
        } catch {
            return TestReport(name: "Balance History Monotonic Daily Series", passed: false, message: error.localizedDescription)
        }
    }
}
