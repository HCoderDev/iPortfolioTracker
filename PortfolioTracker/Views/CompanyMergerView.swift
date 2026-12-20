//
//  CompanyMergerView.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData

/// Standalone navigation page for executing a 2-company stock merger (e.g., REC → PFC).
struct CompanyMergerView: View {
    var body: some View {
        ScrollView {
            CompanyMergerContentView()
                .padding(.vertical, 12)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Company Merger")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Reusable Company Merger UI embedded in both `CompanyMergerView` and `StockSplitMergeView`.
struct CompanyMergerContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    
    @Query(sort: \Asset.name) private var assets: [Asset]
    @Query(sort: \Category.name) private var categories: [Category]
    
    // Source & Target selection
    @State private var sourceAsset: Asset?
    @State private var targetMode: MergerTargetMode = .existing
    @State private var existingTargetAsset: Asset?
    
    // New target company fields
    @State private var newTargetName = ""
    @State private var newTargetTicker = ""
    @State private var newTargetPriceString = ""
    @State private var newTargetCategory: Category?
    
    // Merger parameters
    @State private var mergerDate = Date()
    @State private var sourceSharesString = "1"
    @State private var targetSharesString = "1"
    @State private var fractionalHandling: FractionalShareHandling = .keepExact
    @State private var cashInLieuString = ""
    
    // Migration & cleanup options
    @State private var migrateNotesAndReminders = true
    @State private var addSourceAsAlias = true
    @State private var appendAuditNoteToTransactions = true
    @State private var createMergerSummaryNote = true
    @State private var deleteSourceIfEmpty = true
    
    // UI state
    @State private var showConfirmation = false
    @State private var errorMessage: String?
    @State private var showErrorAlert = false
    @State private var successMessage = ""
    @State private var showSuccessToast = false
    
    var onComplete: (() -> Void)? = nil
    
    private var investmentAssets: [Asset] {
        assets.filter { $0.holdingType == .investment }
    }
    
    private var availableTargets: [Asset] {
        investmentAssets.filter { $0.persistentModelID != sourceAsset?.persistentModelID }
    }
    
    private var currentRequest: CompanyMergerRequest? {
        guard let src = sourceAsset else { return nil }
        let srcShares = Double(sourceSharesString) ?? 0
        let tgtShares = Double(targetSharesString) ?? 0
        let newPrice = Double(newTargetPriceString) ?? 0
        let cashInLieu = Double(cashInLieuString) ?? 0
        
        return CompanyMergerRequest(
            sourceAsset: src,
            targetMode: targetMode,
            existingTargetAsset: existingTargetAsset,
            newTargetName: newTargetName,
            newTargetTicker: newTargetTicker,
            newTargetPrice: newPrice,
            newTargetCategory: newTargetCategory ?? src.category,
            mergerDate: mergerDate,
            sourceShares: srcShares,
            targetShares: tgtShares,
            fractionalHandling: fractionalHandling,
            cashInLieuAmount: cashInLieu,
            migrateNotesAndReminders: migrateNotesAndReminders,
            addSourceAsAlias: addSourceAsAlias,
            appendAuditNoteToTransactions: appendAuditNoteToTransactions,
            createMergerSummaryNote: createMergerSummaryNote,
            deleteSourceIfEmpty: deleteSourceIfEmpty
        )
    }
    
    private var preview: CompanyMergerPreview? {
        guard let req = currentRequest else { return nil }
        return CompanyMergerEngine.buildPreview(request: req)
    }
    
    private var isFormValid: Bool {
        guard let p = preview else { return false }
        return p.affectedTransactionsCount > 0 && p.ratio > 0
    }
    
    var body: some View {
        VStack(spacing: 16) {
            mergerFlowBanner
            sourceAndTargetCard
            ratioAndDateCard
            optionsCard
            
            if let preview {
                previewCard(preview)
            }
            
            if showSuccessToast {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(AppTheme.profit)
                    Text(successMessage)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.profit.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal)
            }
            
            executeButton
        }
        .padding(.bottom, 30)
        .confirmationDialog("Confirm Company Merger?", isPresented: $showConfirmation, titleVisibility: .visible) {
            Button("Execute Merger", role: .destructive) {
                executeMerger()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let src = sourceAsset, let p = preview {
                Text("Merge \(src.name) into \(p.targetDisplayName) at \(sourceSharesString):\(targetSharesString) ratio (\(p.affectedTransactionsCount) transactions). Original purchase dates and cost basis are preserved.")
            }
        }
        .alert("Merger Error", isPresented: $showErrorAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "Unable to complete merger.")
        }
    }
    
    // MARK: - Subviews
    
    private var mergerFlowBanner: some View {
        HStack(spacing: 12) {
            VStack(spacing: 2) {
                Text(sourceAsset?.name ?? "Source (e.g. REC)")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(sourceAsset != nil ? .primary : .secondary)
                    .lineLimit(1)
                if let src = sourceAsset {
                    Text(String(format: "%.2f units", PortfolioMetrics.totalUnits(for: src)))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            
            Image(systemName: "arrow.right.circle.fill")
                .font(.title2)
                .foregroundStyle(AppTheme.accent)
            
            VStack(spacing: 2) {
                let targetTitle: String = {
                    if targetMode == .existing {
                        return existingTargetAsset?.name ?? "Target (e.g. PFC)"
                    } else {
                        let clean = newTargetName.trimmingCharacters(in: .whitespacesAndNewlines)
                        return clean.isEmpty ? "New Company" : clean
                    }
                }()
                let hasTarget = (targetMode == .existing && existingTargetAsset != nil) ||
                    (targetMode == .createNew && !newTargetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Text(targetTitle)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(hasTarget ? AppTheme.accent : .secondary)
                    .lineLimit(1)
                Text(targetMode == .createNew ? "Will be created" : "Surviving company")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal)
    }
    
    private var sourceAndTargetCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("COMPANIES")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
            
            HStack {
                Text("Source Company (Merging Out)")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Picker("Source", selection: $sourceAsset) {
                    Text("Select Source").tag(nil as Asset?)
                    ForEach(investmentAssets) { asset in
                        Text(asset.name).tag(asset as Asset?)
                    }
                }
                .pickerStyle(.menu)
            }
            .onChange(of: sourceAsset) { _, newValue in
                if existingTargetAsset?.persistentModelID == newValue?.persistentModelID {
                    existingTargetAsset = nil
                }
                if newTargetCategory == nil {
                    newTargetCategory = newValue?.category
                }
            }
            
            Divider()
            
            Picker("Target Mode", selection: $targetMode) {
                ForEach(MergerTargetMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            
            if targetMode == .existing {
                HStack {
                    Text("Target Company (Surviving)")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Picker("Target", selection: $existingTargetAsset) {
                        Text("Select Target").tag(nil as Asset?)
                        ForEach(availableTargets) { asset in
                            Text(asset.name).tag(asset as Asset?)
                        }
                    }
                    .pickerStyle(.menu)
                }
            } else {
                VStack(spacing: 10) {
                    TextField("New Company Name (e.g. PFC)", text: $newTargetName)
                        .padding(10)
                        .background(Color(.systemGray6))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    
                    HStack(spacing: 10) {
                        TextField("Ticker (Optional)", text: $newTargetTicker)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.characters)
                            .padding(10)
                            .background(Color(.systemGray6))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        
                        TextField("CMP (Optional)", text: $newTargetPriceString)
                            .keyboardType(.decimalPad)
                            .padding(10)
                            .background(Color(.systemGray6))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    
                    HStack {
                        Text("Category")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Picker("Category", selection: $newTargetCategory) {
                            ForEach(categories.filter { !$0.isBankCategory }) { cat in
                                Text("\(cat.name) (\(cat.currencyCode))").tag(cat as Category?)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal)
    }
    
    private var ratioAndDateCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("SWAP RATIO & DATE")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
            
            DatePicker("Effective Merger Date", selection: $mergerDate, displayedComponents: .date)
                .font(.subheadline.weight(.semibold))
            
            Divider()
            
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Source Shares")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                    TextField("e.g. 1", text: $sourceSharesString)
                        .keyboardType(.decimalPad)
                        .padding(10)
                        .background(Color(.systemGray6))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                
                Image(systemName: "arrow.right")
                    .foregroundStyle(.secondary)
                    .padding(.top, 18)
                
                VStack(alignment: .leading, spacing: 6) {
                    Text("Target Shares")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                    TextField("e.g. 0.5", text: $targetSharesString)
                        .keyboardType(.decimalPad)
                        .padding(10)
                        .background(Color(.systemGray6))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
            
            // Quick ratio presets
            HStack(spacing: 8) {
                ratioPresetChip("1 : 1", src: "1", tgt: "1")
                ratioPresetChip("1 : 0.5", src: "1", tgt: "0.5")
                ratioPresetChip("10 : 6", src: "10", tgt: "6")
                ratioPresetChip("1 : 1.68", src: "1", tgt: "1.68")
            }
            
            Divider()
            
            VStack(alignment: .leading, spacing: 8) {
                Text("Fractional Share Handling")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                
                Picker("Fractional Handling", selection: $fractionalHandling) {
                    ForEach(FractionalShareHandling.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                
                if fractionalHandling == .roundDownCashInLieu {
                    TextField("Cash-in-lieu received (optional, defaults to CMP)", text: $cashInLieuString)
                        .keyboardType(.decimalPad)
                        .padding(10)
                        .background(Color(.systemGray6))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal)
    }
    
    private var optionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("MIGRATION & CLEANUP")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
            
            Toggle("Migrate Notes & Reminders", isOn: $migrateNotesAndReminders)
                .font(.subheadline)
                .tint(AppTheme.accent)
            
            Toggle("Save Source Name as Import Alias", isOn: $addSourceAsAlias)
                .font(.subheadline)
                .tint(AppTheme.accent)
            
            Toggle("Tag Transactions with Merger Audit Note", isOn: $appendAuditNoteToTransactions)
                .font(.subheadline)
                .tint(AppTheme.accent)
            
            Toggle("Create Summary Note on Target", isOn: $createMergerSummaryNote)
                .font(.subheadline)
                .tint(AppTheme.accent)
            
            Toggle(isOn: $deleteSourceIfEmpty) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Delete Source Asset if Empty")
                        .font(.subheadline)
                    Text("Otherwise marks source as completed/archived.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(AppTheme.accent)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal)
    }
    
    private func previewCard(_ p: CompanyMergerPreview) -> some View {
        let tgtSym = currencySymbol(for: p.targetCurrencyCode)
        let srcSym = currencySymbol(for: p.sourceCurrencyCode)
        
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "eye.fill")
                    .foregroundStyle(AppTheme.accentSecondary)
                Text("Merger Preview")
                    .font(.headline.weight(.bold))
                Spacer()
                Text(String(format: "%.4gx", p.ratio))
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(AppTheme.accent.opacity(0.25))
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
            }
            
            Divider().opacity(0.4)
            
            if p.hasCurrencyMismatch {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(AppTheme.warning)
                    Text("Currency mismatch (\(p.sourceCurrencyCode) → \(p.targetCurrencyCode)). Verify the swap ratio accounts for FX conversion.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.warning)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.warning.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            
            if p.affectedTransactionsCount == 0 {
                Text("No transactions found on or before \(mergerDate.formatted(date: .abbreviated, time: .omitted)).")
                    .font(.caption)
                    .foregroundStyle(AppTheme.warning)
            }
            
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                GridRow {
                    metricCell("TXS TO MOVE", "\(p.affectedTransactionsCount)")
                    metricCell("SOURCE COST BASIS", "\(srcSym)\(p.sourceCostBasisToMerge.formattedComma)")
                }
                GridRow {
                    metricCell("SOURCE UNITS", String(format: "%.4f", p.sourceUnitsToMerge))
                    metricCell("TARGET UNITS GAINED", String(format: "%.4f", fractionalHandling == .roundDownCashInLieu ? p.wholeTargetUnitsReceived : p.rawTargetUnitsReceived))
                }
                if fractionalHandling == .roundDownCashInLieu && p.fractionalRemainderUnits > 0.000001 {
                    GridRow {
                        metricCell("FRACTIONAL SOLD", String(format: "%.4f units", p.fractionalRemainderUnits))
                        metricCell("CASH-IN-LIEU", "\(tgtSym)\(p.estimatedCashInLieu.formattedComma)")
                    }
                }
                GridRow {
                    metricCell("COMBINED UNITS", String(format: "%.4f", p.combinedTargetUnits))
                    metricCell("COMBINED AVG PRICE", "\(tgtSym)\(p.combinedAvgBuyPrice.formatted2)")
                }
                if p.notesToMigrateCount > 0 || p.remindersToMigrateCount > 0 {
                    GridRow {
                        metricCell("NOTES MIGRATED", "\(p.notesToMigrateCount)")
                        metricCell("REMINDERS MIGRATED", "\(p.remindersToMigrateCount)")
                    }
                }
            }
        }
        .padding(16)
        .background(AppTheme.cardBackgroundElevated)
        .colorScheme(.dark)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal)
    }
    
    private var executeButton: some View {
        Button {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            showConfirmation = true
        } label: {
            Text("Execute Company Merger")
                .font(.headline.weight(.bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    isFormValid
                        ? AppTheme.heroGradient
                        : LinearGradient(colors: [Color.gray.opacity(0.4)], startPoint: .leading, endPoint: .trailing)
                )
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .padding(.horizontal)
        .disabled(!isFormValid)
    }
    
    private func ratioPresetChip(_ title: String, src: String, tgt: String) -> some View {
        Button {
            sourceSharesString = src
            targetSharesString = tgt
        } label: {
            Text(title)
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background((sourceSharesString == src && targetSharesString == tgt) ? AppTheme.accent : Color(.systemGray6))
                .foregroundStyle((sourceSharesString == src && targetSharesString == tgt) ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
    
    private func metricCell(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white.opacity(0.55))
            Text(value)
                .font(.footnote.weight(.bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    
    private func currencySymbol(for code: String) -> String {
        switch code.uppercased() {
        case "USD": return "$"
        case "INR": return "₹"
        case "EUR": return "€"
        case "GBP": return "£"
        case "JPY": return "¥"
        default: return "\(code) "
        }
    }
    
    private func executeMerger() {
        guard let request = currentRequest else { return }
        do {
            let result = try CompanyMergerEngine.execute(request: request, in: modelContext)
            successMessage = result.summaryMessage
            showSuccessToast = true
            sourceAsset = nil
            existingTargetAsset = nil
            if let onComplete {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    onComplete()
                }
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    dismiss()
                }
            }
        } catch {
            errorMessage = error.localizedDescription
            showErrorAlert = true
        }
    }
}
