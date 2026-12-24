//
//  BankStatementExportView.swift
//  PortfolioTracker
//
//  Period-scoped Bank Account `.xlsx` export sheet supporting Monthly,
//  Yearly (Financial Year / Calendar Year), and Custom Period exports
//  for LLM reconciliation against official bank statements.
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct BankStatementExportView: View {
    @Environment(\.dismiss) private var dismiss

    @Query(filter: #Predicate<BankAccount> { $0.statusRaw != "Archived" }, sort: \BankAccount.nickname)
    private var activeAccounts: [BankAccount]

    let initialAccount: BankAccount?

    @State private var selectedAccount: BankAccount?
    @State private var periodMode: BankExportPeriodMode = .monthly

    // Monthly controls
    @State private var selectedMonth: Int
    @State private var selectedMonthYear: Int

    // Yearly controls
    @State private var yearlyBasis: BankYearlyBasis = .financialYear
    @State private var selectedYearValue: Int

    // Custom controls
    @State private var customStartDate: Date
    @State private var customEndDate: Date

    // Prompt preview & toast
    @State private var showPromptPreview = false
    @State private var toastMessage: String?

    // Export state
    @State private var exportDocument = XLSXDocument()
    @State private var exportFilename = "BankStatement.xlsx"
    @State private var showFileExporter = false
    @State private var shareItemURL: URL?
    @State private var showShareSheet = false
    @State private var exportErrorMessage: String?

    init(account: BankAccount? = nil) {
        self.initialAccount = account
        _selectedAccount = State(initialValue: account)

        let cal = Calendar.current
        let now = Date()
        let comps = cal.dateComponents([.year, .month], from: now)
        let currentYear = comps.year ?? 2026
        let currentMonth = comps.month ?? 1

        _selectedMonth = State(initialValue: currentMonth)
        _selectedMonthYear = State(initialValue: currentYear)
        _selectedYearValue = State(initialValue: BankingCalculator.indianFYStartYear(for: now, calendar: cal))
        _customStartDate = State(initialValue: cal.date(byAdding: .month, value: -1, to: now) ?? now)
        _customEndDate = State(initialValue: now)
    }

    private var resolvedAccount: BankAccount? {
        selectedAccount ?? initialAccount ?? activeAccounts.first
    }

    private var availableYears: [Int] {
        let cal = Calendar.current
        let currentYear = cal.component(.year, from: Date())
        let txYears = resolvedAccount?.transactions.map { cal.component(.year, from: $0.transactionDate) } ?? []
        let minYear = min(currentYear - 10, (txYears.min() ?? currentYear) - 1)
        let maxYear = max(currentYear + 1, (txYears.max() ?? currentYear))
        return Array((minYear...maxYear).reversed())
    }

    private var currentSnapshot: BankStatementExportSnapshot? {
        guard let account = resolvedAccount else { return nil }
        let cal = Calendar.current

        let resolved: (start: Date, end: Date, label: String, slug: String)
        switch periodMode {
        case .monthly:
            resolved = BankStatementExportEngine.monthDateRange(
                year: selectedMonthYear,
                month: selectedMonth,
                calendar: cal
            )
        case .yearly:
            resolved = BankStatementExportEngine.yearDateRange(
                year: selectedYearValue,
                basis: yearlyBasis,
                calendar: cal
            )
        case .custom:
            resolved = BankStatementExportEngine.customDateRange(
                startDate: customStartDate,
                endDate: customEndDate,
                calendar: cal
            )
        }

        return BankStatementExportEngine.buildSnapshot(
            account: account,
            periodMode: periodMode,
            periodLabel: resolved.label,
            filenameSlug: resolved.slug,
            startDate: resolved.start,
            endDate: resolved.end,
            calendar: cal
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    accountSelectorCard
                    periodConfigurationCard

                    if let snapshot = currentSnapshot {
                        reconciliationSummaryCard(snapshot: snapshot)
                        exportActionsCard(snapshot: snapshot)
                        llmPromptCard(snapshot: snapshot)
                        transactionsPreviewCard(snapshot: snapshot)
                    } else {
                        ContentUnavailableView(
                            "No Bank Account Selected",
                            systemImage: "building.columns",
                            description: Text("Create or select an active bank account to export statements.")
                        )
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Export Statement (.xlsx)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .overlay(alignment: .top) {
                if let toast = toastMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(AppTheme.profit)
                        Text(toast)
                            .font(.caption.weight(.bold))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
                    .padding(.top, 10)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .fileExporter(
                isPresented: $showFileExporter,
                document: exportDocument,
                contentType: .xlsxSpreadsheet,
                defaultFilename: exportFilename
            ) { result in
                switch result {
                case .success:
                    showToast("Exported \(exportFilename)")
                case .failure(let error):
                    exportErrorMessage = error.localizedDescription
                }
            }
            .sheet(isPresented: $showShareSheet) {
                if let url = shareItemURL {
                    ShareSheet(items: [url])
                }
            }
            .alert("Export Error", isPresented: Binding(
                get: { exportErrorMessage != nil },
                set: { if !$0 { exportErrorMessage = nil } }
            )) {
                Button("OK") { exportErrorMessage = nil }
            } message: {
                Text(exportErrorMessage ?? "")
            }
        }
    }

    // MARK: - Cards

    private var accountSelectorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Bank Account")
                .font(.headline)

            if activeAccounts.isEmpty {
                Text("No active bank accounts available.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Picker("Bank Account", selection: Binding(
                    get: { resolvedAccount?.id },
                    set: { newId in
                        selectedAccount = activeAccounts.first { $0.id == newId }
                    }
                )) {
                    ForEach(activeAccounts) { acc in
                        Text("\(acc.displayTitle) (\(acc.maskedAccountNumber))")
                            .tag(acc.id as UUID?)
                    }
                }
                .pickerStyle(.menu)
                .tint(AppTheme.accent)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(AppTheme.cardStyle())
    }

    private var periodConfigurationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Export Period")
                .font(.headline)

            Picker("Export Period", selection: $periodMode) {
                ForEach(BankExportPeriodMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Divider()

            switch periodMode {
            case .monthly:
                monthlyControls
            case .yearly:
                yearlyControls
            case .custom:
                customPeriodControls
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(AppTheme.cardStyle())
    }

    private var monthlyControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Month")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Picker("Month", selection: $selectedMonth) {
                        ForEach(1...12, id: \.self) { m in
                            Text(Calendar.current.monthSymbols[m - 1]).tag(m)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(AppTheme.accent)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Year")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Picker("Year", selection: $selectedMonthYear) {
                        ForEach(availableYears, id: \.self) { y in
                            Text(String(y)).tag(y)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(AppTheme.accent)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 8) {
                presetChip("This Month") {
                    let cal = Calendar.current
                    selectedMonth = cal.component(.month, from: Date())
                    selectedMonthYear = cal.component(.year, from: Date())
                }
                presetChip("Last Month") {
                    let cal = Calendar.current
                    if let prev = cal.date(byAdding: .month, value: -1, to: Date()) {
                        selectedMonth = cal.component(.month, from: prev)
                        selectedMonthYear = cal.component(.year, from: prev)
                    }
                }
            }
        }
    }

    private var yearlyControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Year Type")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Picker("Year Type", selection: $yearlyBasis) {
                    ForEach(BankYearlyBasis.allCases) { basis in
                        Text(basis.rawValue).tag(basis)
                    }
                }
                .pickerStyle(.segmented)
            }

            HStack {
                Text(yearlyBasis == .financialYear ? "Financial Year" : "Calendar Year")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Picker("Year", selection: $selectedYearValue) {
                    ForEach(availableYears, id: \.self) { y in
                        if yearlyBasis == .financialYear {
                            Text(String(format: "FY %d-%02d", y, (y + 1) % 100)).tag(y)
                        } else {
                            Text(String(y)).tag(y)
                        }
                    }
                }
                .pickerStyle(.menu)
                .tint(AppTheme.accent)
            }

            HStack(spacing: 8) {
                presetChip("Current FY") {
                    yearlyBasis = .financialYear
                    selectedYearValue = BankingCalculator.indianFYStartYear(for: Date())
                }
                presetChip("Previous FY") {
                    yearlyBasis = .financialYear
                    selectedYearValue = BankingCalculator.indianFYStartYear(for: Date()) - 1
                }
                presetChip("This CY") {
                    yearlyBasis = .calendarYear
                    selectedYearValue = Calendar.current.component(.year, from: Date())
                }
            }
        }
    }

    private var customPeriodControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            DatePicker("From Date", selection: $customStartDate, displayedComponents: .date)
                .font(.subheadline)
            DatePicker("To Date", selection: $customEndDate, displayedComponents: .date)
                .font(.subheadline)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    presetChip("Last 30 Days") {
                        customEndDate = Date()
                        customStartDate = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
                    }
                    presetChip("Last 3 Months") {
                        customEndDate = Date()
                        customStartDate = Calendar.current.date(byAdding: .month, value: -3, to: Date()) ?? Date()
                    }
                    presetChip("Last 6 Months") {
                        customEndDate = Date()
                        customStartDate = Calendar.current.date(byAdding: .month, value: -6, to: Date()) ?? Date()
                    }
                    presetChip("All History") {
                        customEndDate = Date()
                        let minTxDate = resolvedAccount?.transactions.map(\.transactionDate).min()
                        let opening = resolvedAccount?.openingBalanceDate
                        customStartDate = [minTxDate, opening].compactMap { $0 }.min() ?? Date()
                    }
                }
            }
        }
    }

    private func reconciliationSummaryCard(snapshot: BankStatementExportSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(snapshot.periodLabel)
                        .font(.headline)
                    Text("\(snapshot.startDate.formatted(date: .abbreviated, time: .omitted)) – \(snapshot.endDate.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(snapshot.rows.count) Entries")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(AppTheme.accent.opacity(0.14))
                    .foregroundStyle(AppTheme.accent)
                    .clipShape(Capsule())
            }

            Divider()

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    summaryCell(title: "Opening Balance", value: snapshot.openingBalance.formattedINR(), color: .primary)
                    summaryCell(title: "Closing Balance", value: snapshot.closingBalance.formattedINR(), color: .primary)
                }
                GridRow {
                    summaryCell(title: "Total Credits (\(snapshot.creditCount))", value: "+\(snapshot.totalCredits.formattedINR())", color: AppTheme.profit)
                    summaryCell(title: "Total Debits (\(snapshot.debitCount))", value: "-\(snapshot.totalDebits.formattedINR())", color: AppTheme.loss)
                }
            }

            if snapshot.implicitOpeningInPeriod != .zero {
                Text("Includes account opening balance (\(snapshot.implicitOpeningInPeriod.formattedINR())) dated inside this period.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .modifier(AppTheme.cardStyle())
    }

    private func exportActionsCard(snapshot: BankStatementExportSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Export Excel Workbook (.xlsx)")
                .font(.headline)

            Text("Includes two sheets: `Transactions` (chronological rows with Credit, Debit, Running Balance, Reference & Notes) and `Summary & Totals` for instant LLM mismatch comparison.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Button {
                    saveXLSX(snapshot: snapshot)
                } label: {
                    Label("Save .xlsx", systemImage: "arrow.down.doc.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.accent)

                Button {
                    shareXLSX(snapshot: snapshot)
                } label: {
                    Label("Share .xlsx", systemImage: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.bordered)
                .tint(AppTheme.accent)
            }
        }
        .modifier(AppTheme.cardStyle())
    }

    private func llmPromptCard(snapshot: BankStatementExportSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("LLM Statement Comparison Prompt", systemImage: "sparkles")
                    .font(.headline)
                Spacer()
                Button(showPromptPreview ? "Hide" : "Preview") {
                    withAnimation { showPromptPreview.toggle() }
                }
                .font(.caption.weight(.bold))
            }

            Text("Copy this prompt and attach the exported `.xlsx` + your official bank statement (PDF/CSV/Excel) so an LLM can spot missing entries, duplicates, or amount mismatches.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button {
                let prompt = BankStatementExportEngine.generateLLMReconciliationPrompt(for: snapshot)
                UIPasteboard.general.string = prompt
                showToast("LLM Comparison Prompt Copied!")
            } label: {
                Label("Copy LLM Comparison Prompt", systemImage: "doc.on.doc.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.bordered)
            .tint(AppTheme.accentSecondary)

            if showPromptPreview {
                let prompt = BankStatementExportEngine.generateLLMReconciliationPrompt(for: snapshot)
                Text(prompt)
                    .font(.system(.caption2, design: .monospaced))
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .textSelection(.enabled)
            }
        }
        .modifier(AppTheme.cardStyle())
    }

    private func transactionsPreviewCard(snapshot: BankStatementExportSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Statement Preview")
                    .font(.headline)
                Spacer()
                if snapshot.rows.count > 40 {
                    Text("Showing first 40 of \(snapshot.rows.count)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Divider()

            if snapshot.rows.isEmpty {
                Text("No transactions recorded during this period. Exporting will still generate the `.xlsx` workbook with headers and period balances in `Summary & Totals`.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(snapshot.rows.prefix(40)) { row in
                    let tx = row.transaction
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tx.txDescription)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                            Text("\(tx.transactionDate.formatted(date: .abbreviated, time: .omitted)) · \(tx.transactionType.rawValue)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            let prefix = tx.entrySide == .credit ? "+" : "-"
                            Text("\(prefix)\(tx.amount.formattedINR())")
                                .font(.caption.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(tx.entrySide == .credit ? AppTheme.profit : AppTheme.loss)
                            Text("Bal: \(row.runningBalance.formattedINR())")
                                .font(.system(size: 10))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    Divider()
                }
            }
        }
        .modifier(AppTheme.cardStyle())
    }

    // MARK: - Helpers

    private func summaryCell(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func presetChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(AppTheme.accent.opacity(0.12))
            .foregroundStyle(AppTheme.accent)
            .clipShape(Capsule())
            .buttonStyle(.plain)
    }

    private func saveXLSX(snapshot: BankStatementExportSnapshot) {
        guard let data = BankStatementExportEngine.generateXLSXData(snapshot: snapshot) else {
            exportErrorMessage = "Could not build the Excel (.xlsx) workbook."
            return
        }
        exportFilename = BankStatementExportEngine.defaultFilename(for: snapshot)
        exportDocument = XLSXDocument(data: data)
        showFileExporter = true
    }

    private func shareXLSX(snapshot: BankStatementExportSnapshot) {
        guard let data = BankStatementExportEngine.generateXLSXData(snapshot: snapshot) else {
            exportErrorMessage = "Could not build the Excel (.xlsx) workbook."
            return
        }
        let filename = BankStatementExportEngine.defaultFilename(for: snapshot)
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        do {
            try data.write(to: tempURL, options: .atomic)
            shareItemURL = tempURL
            showShareSheet = true
        } catch {
            exportErrorMessage = "Failed to prepare temporary .xlsx file: \(error.localizedDescription)"
        }
    }

    private func showToast(_ message: String) {
        withAnimation { toastMessage = message }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            withAnimation {
                if toastMessage == message {
                    toastMessage = nil
                }
            }
        }
    }
}
