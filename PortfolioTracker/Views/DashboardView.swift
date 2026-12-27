//
//  DashboardView.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct DashboardView: View {
    @EnvironmentObject private var appState: AppState
    @Query(sort: \Category.name) private var categories: [Category]
    @Query(sort: \Asset.name) private var allAssets: [Asset]
    @Query(sort: \Currency.code) private var currencies: [Currency]
    @Query(sort: \BankAccount.nickname) private var bankAccounts: [BankAccount]
    @Query(sort: \FixedDeposit.maturityDate) private var fixedDeposits: [FixedDeposit]
    @Query(sort: \CreditCard.cardName) private var creditCards: [CreditCard]
    @Query(sort: \PassiveIncomeEntry.creditDate, order: .reverse) private var bankInterestEntries: [PassiveIncomeEntry]
    @Query(sort: \ExpenseEntry.expenseDate, order: .reverse) private var expenseEntries: [ExpenseEntry]
    
    @State private var databasePickerRequest: DatabasePickerRequest?
    @State private var existingBackupURLToReplace: URL?
    @State private var isImportingDatabase = false
    @State private var alertMessage: String?
    @State private var dashboardCurrency: String = "INR"
    
    private var backupFilename: String {
        "PortfolioTrackerBackup-\(Date().formatted(.iso8601.year().month().day()))"
    }
    
    private func convert(_ value: Double, from srcCode: String, to tgtCode: String) -> Double {
        guard
            let srcCurrency = currencies.first(where: { $0.code == srcCode }),
            srcCurrency.exchangeRate != 0,
            let tgtCurrency = currencies.first(where: { $0.code == tgtCode }),
            tgtCurrency.exchangeRate != 0
        else {
            if srcCode == tgtCode {
                return value
            }
            if srcCode == "USD" && tgtCode == "INR" {
                return value * 83.0
            }
            if srcCode == "INR" && tgtCode == "USD" {
                return value / 83.0
            }
            return value
        }
        return (value * srcCurrency.exchangeRate) / tgtCurrency.exchangeRate
    }
    
    private var portfolioData: (totalValue: Double, categoryAllocations: [PieSlice], categoryCards: [CategoryCardData], driftedCategories: [String]) {
        var totalValue = 0.0
        var allocations: [PieSlice] = []
        var cards: [CategoryCardData] = []
        var linkedAccountIDs: Set<UUID> = []

        let rateByCode = Dictionary(uniqueKeysWithValues: currencies.map { ($0.code, $0.exchangeRate) })
        let assetsByCategory = Dictionary(grouping: allAssets, by: { $0.category?.persistentModelID })
        let activeBanksByCategory = Dictionary(
            grouping: bankAccounts.filter { $0.status != .archived && $0.category != nil },
            by: { $0.category!.persistentModelID }
        )

        let targetsSum = categories.reduce(0.0) { $0 + $1.targetAllocationPercent }
        let checkDrift = abs(targetsSum - 100.0) < 0.01
        var driftCandidates: [(name: String, target: Double, val: Double)] = []
        var totalDriftPortfolioVal = 0.0

        for category in categories {
            let assetsInCat = assetsByCategory[category.persistentModelID] ?? []
            var catInvested = 0.0
            var catCurrentValue = 0.0
            var catCurrentValueInINR = 0.0
            var catDriftValINR = 0.0
            var assetRows: [AssetRowData] = []
            var bankRows: [BankCardRowData] = []

            let inrRate: Double = {
                if category.currencyCode == "INR" { return 1.0 }
                if let curRate = rateByCode[category.currencyCode], curRate > 0 { return curRate }
                return category.lastInrExchangeRate ?? 1.0
            }()

            for asset in assetsInCat {
                if PortfolioMetrics.isSoldOff(asset) { continue }
                let units = PortfolioMetrics.totalUnits(for: asset)
                guard units > 0 else { continue }

                let invested = dashboardCurrency == "INR" ? PortfolioMetrics.investedValueInINR(for: asset, rate: inrRate) : PortfolioMetrics.investedValue(for: asset)
                let localValue = PortfolioMetrics.currentValue(for: asset)
                let value = dashboardCurrency == "INR" ? (localValue * inrRate) : localValue

                catInvested += invested
                catCurrentValue += value
                assetRows.append(AssetRowData(asset: asset, value: value))

                let valueInINR = localValue * inrRate
                catCurrentValueInINR += dashboardCurrency == "INR" ? value : valueInINR
                catDriftValINR += valueInINR
            }

            if category.isBankCategory {
                let linkedBanks = activeBanksByCategory[category.persistentModelID] ?? []
                for bank in linkedBanks {
                    linkedAccountIDs.insert(bank.id)
                    let bal = bank.currentBalance.doubleValue
                    let fdVal = bank.totalActiveFDValue.doubleValue
                    let fdPrin = bank.activeFixedDeposits.reduce(Decimal.zero) { $0 + $1.principalAmount }.doubleValue
                    let ccOut = bank.totalCreditCardOutstanding.doubleValue
                    catInvested += bal + fdPrin - ccOut
                    catCurrentValue += bal + fdVal - ccOut
                    catCurrentValueInINR += bal + fdVal - ccOut
                    catDriftValINR += bal + fdVal
                    bankRows.append(BankCardRowData(
                        account: bank,
                        balance: bal,
                        fdValue: fdVal,
                        activeFDCount: bank.activeFixedDeposits.count,
                        ccOutstanding: ccOut,
                        totalValue: bal + fdVal - ccOut
                    ))
                }
            }

            totalValue += catCurrentValueInINR
            if checkDrift {
                driftCandidates.append((category.name, category.targetAllocationPercent, catDriftValINR))
                totalDriftPortfolioVal += catDriftValINR
            }

            if catCurrentValueInINR > 0 {
                allocations.append(PieSlice(label: category.name, value: catCurrentValueInINR))
            }

            assetRows.sort(by: { $0.value > $1.value })
            bankRows.sort(by: { $0.totalValue > $1.totalValue })

            cards.append(CategoryCardData(
                category: category,
                invested: catInvested,
                currentValue: catCurrentValue,
                gainLoss: catCurrentValue - catInvested,
                assets: assetRows,
                bankAccounts: bankRows
            ))
        }

        let standaloneAccounts = bankAccounts.filter { !linkedAccountIDs.contains($0.id) }
        let standaloneFDs = fixedDeposits.filter { fd in
            guard let acc = fd.bankAccount else { return true }
            return !linkedAccountIDs.contains(acc.id)
        }
        let standaloneCards = creditCards.filter { card in
            guard let acc = card.bankAccount else { return true }
            return !linkedAccountIDs.contains(acc.id)
        }
        let bankBalancesINR = BankingPortfolioIntegration.totalBankBalance(accounts: standaloneAccounts).doubleValue
        let fdValueINR = BankingPortfolioIntegration.totalFDCurrentValue(fixedDeposits: standaloneFDs).doubleValue
        let standaloneCCOut = BankingPortfolioIntegration.totalCreditCardOutstanding(cards: standaloneCards).doubleValue

        if bankBalancesINR > 0 {
            totalValue += bankBalancesINR
            allocations.append(PieSlice(label: "Bank Balances", value: bankBalancesINR))
        }
        if fdValueINR > 0 {
            totalValue += fdValueINR
            allocations.append(PieSlice(label: "Fixed Deposits", value: fdValueINR))
        }
        if standaloneCCOut > 0 {
            totalValue -= standaloneCCOut
        }

        allocations.sort(by: { $0.value > $1.value })
        cards.sort(by: { $0.currentValue > $1.currentValue })

        var drifted: [String] = []
        if checkDrift && totalDriftPortfolioVal > 0 {
            for item in driftCandidates {
                let actualPercent = (item.val / totalDriftPortfolioVal) * 100.0
                if abs(actualPercent - item.target) > 5.0 {
                    drifted.append(item.name)
                }
            }
        }

        return (totalValue, allocations, cards, drifted)
    }
    
    @State private var showLayoutSettings = false
    
    var body: some View {
        let data = portfolioData
        
        ScrollView {
            VStack(spacing: 20) {
                // Drift Warning Banner (Apple Caution HIG Banner)
                let driftedCats = data.driftedCategories
                if !driftedCats.isEmpty {
                    NavigationLink(destination: PortfolioRebalancerView()) {
                        HStack(spacing: 14) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.title3)
                                .foregroundStyle(AppTheme.warning)
                            
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Portfolio Allocation Drift Alert")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(.primary)
                                Text("Asset allocations drifted by > ±5% in \(driftedCats.joined(separator: ", ")). Click to rebalance.")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                            
                            Spacer()
                            
                            Text("Rebalance")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(AppTheme.accent)
                            
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(14)
                        .background(AppTheme.warning.opacity(0.1))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(AppTheme.warning.opacity(0.3), lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                
                // Executive Networth Hero Card
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("TOTAL PORTFOLIO NETWORTH")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Image(systemName: "chart.pie.fill")
                            .font(.caption)
                            .foregroundStyle(AppTheme.accent)
                    }
                    
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("₹\(data.totalValue.formattedCompact(currencyCode: dashboardCurrency))")
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .foregroundStyle(.primary)
                        
                        Text("(₹\(data.totalValue.formattedComma))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(AppTheme.cardStyle())
                
                // Financial Independence Tracker Card
                FICalculationCard(currentNetWorth: data.totalValue)
                
                // Banking & Fixed Deposits Integration Card
                if !bankAccounts.isEmpty || !fixedDeposits.isEmpty || !creditCards.isEmpty || !expenseEntries.isEmpty {
                    let activeBanks = BankingPortfolioIntegration.activeBankAccounts(from: bankAccounts)
                    let bankTotal = BankingPortfolioIntegration.totalBankBalance(accounts: bankAccounts)
                    let fdTotal = BankingPortfolioIntegration.totalFDCurrentValue(fixedDeposits: fixedDeposits)
                    let ccTotal = BankingPortfolioIntegration.totalCreditCardOutstanding(cards: creditCards)
                    let combinedTotal = bankTotal + fdTotal - ccTotal
                    let currentFY = BankingCalculator.indianFinancialYear(for: Date())
                    let fyInterest = BankingPortfolioIntegration.totalInterestEarned(entries: bankInterestEntries, financialYear: currentFY)
                    let cal = Calendar.current
                    let now = Date()
                    let monthlySpend = BankingPortfolioIntegration.totalExpenseAmount(
                        BankingPortfolioIntegration.monthlyExpenses(
                            entries: expenseEntries,
                            year: cal.component(.year, from: now),
                            month: cal.component(.month, from: now)
                        )
                    )
                    let awaitingCount = BankingPortfolioIntegration.fdsAwaitingInstructions(from: fixedDeposits).count
                    let maturingSoon = BankingPortfolioIntegration.fdsMaturingWithin(days: 30, from: fixedDeposits).count
                    let openDepositCount = fixedDeposits.filter { $0.status.isOpen }.count
                    
                    NavigationLink(destination: BankingModuleView()) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("Banking, Cards & Expenses", systemImage: "building.columns.fill")
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if awaitingCount > 0 {
                                    Text("\(awaitingCount) Action")
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(AppTheme.loss.opacity(0.15))
                                        .foregroundStyle(AppTheme.loss)
                                        .clipShape(Capsule())
                                } else if maturingSoon > 0 {
                                    Text("\(maturingSoon) Maturing ≤30d")
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(AppTheme.warning.opacity(0.15))
                                        .foregroundStyle(AppTheme.warning)
                                        .clipShape(Capsule())
                                }
                                Text(combinedTotal.formattedINR())
                                    .font(.subheadline.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(.primary)
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Divider()
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Balances (\(activeBanks.count))")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text(bankTotal.formattedINR())
                                        .font(.caption.weight(.bold))
                                        .monospacedDigit()
                                        .foregroundStyle(AppTheme.accent)
                                }
                                Spacer()
                                VStack(alignment: .center, spacing: 2) {
                                    Text("FDs & RDs (\(openDepositCount))")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text(fdTotal.formattedINR())
                                        .font(.caption.weight(.bold))
                                        .monospacedDigit()
                                        .foregroundStyle(AppTheme.accentSecondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("Card Dues")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text(ccTotal.formattedINR())
                                        .font(.caption.weight(.bold))
                                        .monospacedDigit()
                                        .foregroundStyle(ccTotal > 0 ? AppTheme.loss : AppTheme.profit)
                                }
                            }
                            HStack {
                                Text("Interest (\(currentFY)): \(fyInterest.formattedINR())")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(AppTheme.profit)
                                Spacer()
                                Text("This Month Spend: \(monthlySpend.formattedINR())")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(AppTheme.warning)
                            }
                        }
                        .modifier(AppTheme.cardStyle())
                    }
                    .buttonStyle(.plain)
                }
                
                // Allocation Card (Pie Chart & Table Toggle)
                if !data.categoryAllocations.isEmpty {
                    AllocationChartOrTableCard(
                        title: "Asset Allocation",
                        subtitle: "Category-wise distribution of investments",
                        slices: data.categoryAllocations,
                        currencyCode: "INR"
                    )
                }

                
                // Category Performance Section Header
                HStack {
                    Text("Category Performance")
                        .font(.title3.weight(.bold))
                    Spacer()
                }
                .padding(.top, 8)
                
                // Category Dashboard Cards
                ForEach(data.categoryCards) { card in
                    let cardCurrencyCode = dashboardCurrency == "INR" ? "INR" : card.category.currencyCode
                    CategoryDashboardCard(card: card, currencyCode: cardCurrencyCode)
                }
            }
            .padding(20)
        }
        .navigationTitle("Dashboard")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        showLayoutSettings = true
                    } label: {
                        Label("Layout & Theme Options", systemImage: "paintbrush")
                    }
                    
                    Divider()
                    
                    Button {
                        do {
                            let snapshotURL = try appState.exportDatabaseSnapshotFile(suggestedFilename: backupFilename)
                            databasePickerRequest = .exportCopy(sourceURL: snapshotURL)
                        } catch {
                            alertMessage = error.localizedDescription
                        }
                    } label: {
                        Label("Export Database Backup", systemImage: "square.and.arrow.up")
                    }

                    Button {
                        databasePickerRequest = .pickExistingToReplace
                    } label: {
                        Label("Replace Existing Backup...", systemImage: "arrow.triangle.2.circlepath.doc.on.clipboard")
                    }
                    
                    Button {
                        isImportingDatabase = true
                    } label: {
                        Label("Import Database Restore", systemImage: "square.and.arrow.down")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                }
            }
        }
        .sheet(isPresented: $showLayoutSettings) {
            LayoutAndThemeSettingsSheet()
        }
        .navigationDestination(for: Category.self) { category in

            CategoryDetailView(category: category)
        }
        .navigationDestination(for: Asset.self) { asset in
            AssetDetailView(asset: asset)
        }
        .background(
            DatabaseDocumentPickerPresenter(
                request: $databasePickerRequest,
                onExportCompleted: { result in
                    switch result {
                    case .success:
                        alertMessage = "Database backup exported successfully."
                    case .failure(let error):
                        alertMessage = error.localizedDescription
                    }
                },
                onExistingFileSelected: { targetURL in
                    existingBackupURLToReplace = targetURL
                }
            )
        )
        .confirmationDialog(
            "Replace Existing Backup?",
            isPresented: Binding(
                get: { existingBackupURLToReplace != nil },
                set: { isPresented in
                    if !isPresented {
                        existingBackupURLToReplace = nil
                    }
                }
            ),
            titleVisibility: .visible
        ) {
            Button("Replace Backup", role: .destructive) {
                guard let targetURL = existingBackupURLToReplace else { return }
                existingBackupURLToReplace = nil
                do {
                    let snapshotData = try appState.exportDatabaseSnapshotData()
                    try SQLiteDatabaseManager.overwriteExternalDatabase(at: targetURL, with: snapshotData)
                    alertMessage = "Replaced \"\(targetURL.lastPathComponent)\" successfully."
                } catch {
                    alertMessage = error.localizedDescription
                }
            }
            Button("Cancel", role: .cancel) {
                existingBackupURLToReplace = nil
            }
        } message: {
            if let url = existingBackupURLToReplace {
                Text("This will overwrite \"\(url.lastPathComponent)\" with a fresh backup of your current portfolio database.")
            }
        }
        .fileImporter(
            isPresented: $isImportingDatabase,
            allowedContentTypes: UTType.sqliteImportTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task {
                    do {
                        try await appState.importDatabase(from: url)
                        await MainActor.run {
                            alertMessage = "Database restored successfully."
                        }
                    } catch {
                        await MainActor.run {
                            alertMessage = error.localizedDescription
                        }
                    }
                }
            case .failure(let error):
                alertMessage = error.localizedDescription
            }
        }
        .alert("Portfolio Database", isPresented: Binding(
            get: { alertMessage != nil },
            set: { isPresented in
                if !isPresented {
                    alertMessage = nil
                }
            }
        ), actions: {
            Button("OK") {
                alertMessage = nil
            }
        }, message: {
            Text(alertMessage ?? "")
        })
    }
}

// MARK: - Supporting Data Structs

struct AssetRowData: Identifiable {
    var id: PersistentIdentifier { asset.persistentModelID }
    let asset: Asset
    let value: Double
}

struct BankCardRowData: Identifiable {
    var id: UUID { account.id }
    let account: BankAccount
    let balance: Double
    let fdValue: Double
    let activeFDCount: Int
    let ccOutstanding: Double
    let totalValue: Double
}

struct CategoryCardData: Identifiable {
    var id: PersistentIdentifier { category.persistentModelID }
    let category: Category
    let invested: Double
    let currentValue: Double
    let gainLoss: Double
    let assets: [AssetRowData]
    let bankAccounts: [BankCardRowData]
    
    var totalHoldingsCount: Int {
        assets.count + bankAccounts.count
    }
}

// MARK: - Category Dashboard Card

struct CategoryDashboardCard: View {
    let card: CategoryCardData
    let currencyCode: String
    
    private var currencySymbol: String {
        currencyCode == "INR" ? "₹" : "$"
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(value: card.category) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(card.category.name)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.primary)
                            if card.category.isBankCategory {
                                Text("BANK")
                                    .font(.system(size: 9, weight: .bold))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(AppTheme.profit.opacity(0.14))
                                    .foregroundStyle(AppTheme.profit)
                                    .clipShape(Capsule())
                            }
                        }
                        let noun = card.category.isBankCategory && card.assets.isEmpty ? "active bank" : "active holding"
                        Text("\(currencyCode) · \(card.totalHoldingsCount) \(noun)\(card.totalHoldingsCount == 1 ? "" : "s")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("\(currencySymbol)\(card.currentValue.formattedCompact(currencyCode: currencyCode))")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .foregroundStyle(.primary)
                        
                        GainLossBadge(value: card.gainLoss, percentage: card.invested > 0 ? (card.gainLoss / card.invested) * 100.0 : nil, isCompact: true, currencyCode: currencyCode)
                    }
                }
            }
            .buttonStyle(.plain)
            
            if !card.bankAccounts.isEmpty {
                Divider()
                    .padding(.vertical, 2)
                
                VStack(spacing: 8) {
                    ForEach(card.bankAccounts) { bankRow in
                        NavigationLink(destination: BankAccountDetailView(account: bankRow.account)) {
                            HStack(alignment: .center) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(bankRow.account.displayTitle)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(.primary)
                                    Text("Bal: ₹\(bankRow.balance.formattedCompact(currencyCode: "INR"))"
                                         + (bankRow.activeFDCount > 0 ? " · \(bankRow.activeFDCount) FD/RD: ₹\(bankRow.fdValue.formattedCompact(currencyCode: "INR"))" : "")
                                         + (bankRow.ccOutstanding > 0 ? " · Card Due: ₹\(bankRow.ccOutstanding.formattedCompact(currencyCode: "INR"))" : ""))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                
                                Spacer()
                                
                                Text("₹\(bankRow.totalValue.formattedCompact(currencyCode: "INR"))")
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                    .foregroundStyle(AppTheme.accent)
                            }
                            .padding(.vertical, 3)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            
            if !card.assets.isEmpty {
                Divider()
                    .padding(.vertical, 2)
                
                VStack(spacing: 8) {
                    ForEach(card.assets) { row in
                        NavigationLink(value: row.asset) {
                            HStack(alignment: .center, spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(row.asset.name)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    
                                    AssetLastUpdatedBadge(asset: row.asset, prefix: "Updated:")
                                }
                                
                                Spacer()
                                
                                Text("\(currencySymbol)\(row.value.formattedCompact(currencyCode: currencyCode))")
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                    .foregroundStyle(AppTheme.accent)
                            }
                            .padding(.vertical, 3)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .modifier(AppTheme.cardStyle())
    }
}

