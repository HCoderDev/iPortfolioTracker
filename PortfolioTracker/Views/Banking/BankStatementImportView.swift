//
//  BankStatementImportView.swift
//  PortfolioTracker
//
//  Excel / CSV import wizard for Bank Account statements featuring a
//  built-in copy-pastable LLM prompt generator, column & type mapping,
//  multi-pass duplicate detection, pre-import confirmation, row editing,
//  and post-import Undo.
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct BankStatementImportView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Query(filter: #Predicate<BankAccount> { $0.statusRaw != "Archived" }, sort: \BankAccount.nickname)
    private var activeAccounts: [BankAccount]

    let initialAccount: BankAccount?

    // Wizard Step: 1 = LLM Prompt & File, 2 = Column & Type Mapping, 3 = Review & Duplicates
    @State private var currentStep: Int = 1

    // LLM Prompt State
    @State private var promptStartDate: Date = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
    @State private var promptEndDate: Date = Date()
    @State private var showPromptPreview = false
    @State private var showCopiedToast = false

    // Account & File State
    @State private var selectedAccount: BankAccount?
    @State private var isDocumentPickerPresented = false
    @State private var selectedFileURL: URL?
    @State private var selectedFileName: String = ""
    @State private var fileRawGrid: [[String]] = []
    @State private var sheetNames: [String] = []
    @State private var selectedSheetName: String = ""
    @State private var headerRowOffset: Int = 0

    // Sample CSV Export
    @State private var templateDocument = CSVDocument()
    @State private var showTemplateExporter = false

    // Mappings & Parsed Rows
    @State private var columnMappings: [Int: BankImportField] = [:]
    @State private var typeOverrides: [String: BankTransactionType] = [:]
    @State private var parsedRows: [ParsedBankImportRow] = []

    // Edit Row, Confirmation, Import & Undo State
    private struct RowEditorContext: Identifiable {
        let id = UUID()
        let row: ParsedBankImportRow
        let startAsTransfer: Bool
    }

    @State private var rowEditorContext: RowEditorContext?
    @State private var showConfirmImportDialog = false
    @State private var isImporting = false
    @State private var postImportReport: BankPostImportReport?
    @State private var errorMessage: String?

    init(account: BankAccount? = nil) {
        self.initialAccount = account
        _selectedAccount = State(initialValue: account)
    }

    private var resolvedAccount: BankAccount? {
        selectedAccount ?? initialAccount ?? activeAccounts.first
    }

    private var dataRows: [[String]] {
        guard fileRawGrid.count > headerRowOffset else { return [] }
        return Array(fileRawGrid.dropFirst(headerRowOffset))
    }

    private var headerRow: [String] {
        dataRows.first ?? []
    }

    private var dataContentRows: [[String]] {
        guard dataRows.count > 1 else { return [] }
        return Array(dataRows.dropFirst(1))
    }

    private var uniqueRawTypeValues: [String] {
        guard let tCol = columnMappings.first(where: { $0.value == .transactionType })?.key else {
            return []
        }
        var seen = Set<String>()
        var ordered: [String] = []
        for row in dataContentRows where row.indices.contains(tCol) {
            let val = row[tCol].trimmingCharacters(in: .whitespacesAndNewlines)
            if !val.isEmpty && !seen.contains(val) {
                seen.insert(val)
                ordered.append(val)
            }
        }
        return ordered
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                stepIndicatorHeader
                Divider()

                ScrollView {
                    VStack(spacing: 18) {
                        switch currentStep {
                        case 1:
                            step1PromptAndFile
                        case 2:
                            step2Mapping
                        case 3:
                            step3ReviewAndDuplicates
                        default:
                            EmptyView()
                        }
                    }
                    .padding()
                }

                Divider()
                bottomBar
            }
            .navigationTitle("Bank Statement Import")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .overlay(alignment: .top) {
                if showCopiedToast {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(AppTheme.profit)
                        Text("LLM Prompt Copied to Clipboard!")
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
            .fileImporter(
                isPresented: $isDocumentPickerPresented,
                allowedContentTypes: [
                    .commaSeparatedText,
                    .plainText,
                    UTType(filenameExtension: "csv") ?? .commaSeparatedText,
                    UTType(filenameExtension: "xlsx") ?? .data,
                    UTType(filenameExtension: "xls") ?? .data
                ],
                allowsMultipleSelection: false
            ) { result in
                handleFileSelection(result: result)
            }
            .fileExporter(
                isPresented: $showTemplateExporter,
                document: templateDocument,
                contentType: .commaSeparatedText,
                defaultFilename: "Bank_Statement_Import_Template.csv"
            ) { _ in }
            .sheet(item: $rowEditorContext) { ctx in
                let otherAccounts = activeAccounts.filter { $0.id != resolvedAccount?.id }
                EditParsedBankImportRowSheet(
                    row: ctx.row,
                    currentAccount: resolvedAccount,
                    otherAccounts: otherAccounts,
                    startAsTransfer: ctx.startAsTransfer
                ) { updatedRow in
                    if let idx = parsedRows.firstIndex(where: { $0.id == updatedRow.id }) {
                        parsedRows[idx] = updatedRow
                        rerunDuplicateDetection()
                    }
                }
            }
            .sheet(item: $postImportReport) { report in
                BankImportResultSummarySheet(
                    report: report,
                    onDone: { dismiss() },
                    onUndo: { undoImport(report: report) }
                )
            }
            .confirmationDialog(
                "Import Selected Entries?",
                isPresented: $showConfirmImportDialog,
                titleVisibility: .visible
            ) {
                let selectedValid = parsedRows.filter { $0.isSelected && $0.isValid }
                Button("Import \(selectedValid.count) Statement Entries") {
                    executeFinalImport()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(confirmDialogMessage)
            }
            .alert("Import Notice", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
            .onAppear {
                if selectedAccount == nil {
                    selectedAccount = initialAccount ?? activeAccounts.first(where: { !$0.isCashInHand }) ?? activeAccounts.first
                }
            }
        }
    }

    private var confirmDialogMessage: String {
        let selectedValid = parsedRows.filter { $0.isSelected && $0.isValid }
        let credits = selectedValid.filter { $0.entrySide == .credit }
        let debits = selectedValid.filter { $0.entrySide == .debit }
        let creditSum = credits.reduce(Decimal.zero) { $0 + ($1.amount ?? .zero) }
        let debitSum = debits.reduce(Decimal.zero) { $0 + ($1.amount ?? .zero) }
        let skippedDups = parsedRows.filter { !$0.isSelected && $0.duplicateStatus.isDuplicate }.count
        let selectedDups = selectedValid.filter { $0.duplicateStatus.isDuplicate }.count
        let pairedTransfers = selectedValid.filter(\.isPairedTransfer).count

        var lines: [String] = []
        lines.append("Account: \(resolvedAccount?.displayTitle ?? "Bank Account")")
        lines.append("Adding \(selectedValid.count) entries: \(credits.count) Credits (\(creditSum.formattedINR())), \(debits.count) Debits (\(debitSum.formattedINR())).")
        if pairedTransfers > 0 {
            lines.append("Includes \(pairedTransfers) paired Inter-Bank Transfer(s) updating both source and destination accounts.")
        }
        if skippedDups > 0 {
            lines.append("Skipping \(skippedDups) detected duplicate(s).")
        }
        if selectedDups > 0 {
            lines.append("Warning: \(selectedDups) flagged duplicate row(s) remain checked and will be imported.")
        }
        lines.append("You can edit any entry after import or undo the entire batch immediately.")
        return lines.joined(separator: "\n")
    }

    // MARK: - Step Indicator

    private var stepIndicatorHeader: some View {
        HStack(spacing: 10) {
            stepBadge(number: 1, title: "Prompt & File")
            Rectangle().fill(currentStep >= 2 ? AppTheme.accent : Color.gray.opacity(0.25)).frame(width: 18, height: 2)
            stepBadge(number: 2, title: "Columns & Types")
            Rectangle().fill(currentStep >= 3 ? AppTheme.accent : Color.gray.opacity(0.25)).frame(width: 18, height: 2)
            stepBadge(number: 3, title: "Review & Import")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground))
    }

    private func stepBadge(number: Int, title: String) -> some View {
        let isActive = currentStep == number
        let isDone = currentStep > number
        return HStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(isDone ? AppTheme.profit : (isActive ? AppTheme.accent : Color.gray.opacity(0.2)))
                    .frame(width: 22, height: 22)
                if isDone {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                } else {
                    Text("\(number)")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(isActive ? .white : .secondary)
                }
            }
            Text(title)
                .font(.system(size: 12, weight: isActive ? .bold : .medium))
                .foregroundStyle(isActive ? .primary : .secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Capsule().fill(isActive ? AppTheme.accent.opacity(0.12) : Color.clear))
    }

    // MARK: - Step 1: Copy-Pastable LLM Prompt + File & Account Selection

    private var step1PromptAndFile: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Target Account Picker
            VStack(alignment: .leading, spacing: 8) {
                Text("1. Target Bank Account")
                    .font(.headline)

                Picker("Bank Account", selection: $selectedAccount) {
                    ForEach(activeAccounts) { acc in
                        Text("\(acc.displayTitle) (\(acc.currentBalance.formattedINR()))")
                            .tag(acc as BankAccount?)
                    }
                }
                .pickerStyle(.menu)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.systemGray6))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }

            // Copy-Pastable LLM Prompt Builder
            if let acc = resolvedAccount {
                llmPromptSection(for: acc)
            }

            // Browse CSV / Excel
            VStack(alignment: .leading, spacing: 10) {
                Text("3. Select Excel (.xlsx) or CSV Statement File")
                    .font(.headline)

                if selectedFileURL == nil {
                    Button {
                        isDocumentPickerPresented = true
                    } label: {
                        HStack {
                            Image(systemName: "doc.badge.plus")
                                .font(.title2)
                            Text("Browse Excel / CSV File")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(AppTheme.accent.opacity(0.1))
                        .foregroundStyle(AppTheme.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(AppTheme.accent, style: StrokeStyle(lineWidth: 1.5, dash: [6]))
                        )
                    }
                } else {
                    HStack {
                        Image(systemName: selectedFileName.lowercased().hasSuffix(".csv") ? "doc.text.fill" : "tablecells.fill")
                            .font(.title2)
                            .foregroundStyle(AppTheme.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(selectedFileName)
                                .font(.subheadline.weight(.bold))
                            Text("\(fileRawGrid.count) total row(s) loaded")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Change") {
                            isDocumentPickerPresented = true
                        }
                        .font(.caption)
                        .buttonStyle(.bordered)
                    }
                    .padding()
                    .background(Color(.systemGray6))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }

                Button {
                    templateDocument = CSVDocument(text: BankStatementImportEngine.sampleCSV())
                    showTemplateExporter = true
                } label: {
                    HStack {
                        Image(systemName: "arrow.down.doc.fill")
                        Text("Download Sample Bank Statement CSV")
                            .font(.caption.weight(.bold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
                .tint(AppTheme.accent)
            }

            if !sheetNames.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Excel Worksheet")
                        .font(.subheadline.weight(.semibold))
                    Picker("Sheet", selection: $selectedSheetName) {
                        ForEach(sheetNames, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                    .pickerStyle(.menu)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.systemGray6))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .onChange(of: selectedSheetName) { _, newSheet in
                        reloadSheetContent(sheetName: newSheet)
                    }
                }
            }

            if !fileRawGrid.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("4. Skip Header / Title Rows")
                            .font(.headline)
                        Spacer()
                        Stepper("Skip \(headerRowOffset)", value: $headerRowOffset, in: 0...max(0, fileRawGrid.count - 1))
                            .labelsHidden()
                        Text("Skip \(headerRowOffset)")
                            .font(.subheadline.weight(.bold))
                    }
                    Text("Adjust if the file has bank metadata rows above the column headers.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    filePreviewBox
                }
            }
        }
    }

    @ViewBuilder
    private func llmPromptSection(for account: BankAccount) -> some View {
        let promptText = BankStatementImportEngine.generateLLMPrompt(
            for: account,
            startDate: promptStartDate,
            endDate: promptEndDate,
            existingTransactions: account.transactions
        )

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("2. Copy LLM Prompt (Generate CSV / Excel)")
                        .font(.headline)
                    Text("Paste your statement text, PDF, or screenshot with this prompt into ChatGPT, Claude, or Gemini.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            // Quick date presets
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    datePresetChip("This Month") {
                        let cal = Calendar.current
                        let now = Date()
                        promptStartDate = cal.date(from: cal.dateComponents([.year, .month], from: now)) ?? now
                        promptEndDate = now
                    }
                    datePresetChip("Last Month") {
                        let cal = Calendar.current
                        let thisMonthStart = cal.date(from: cal.dateComponents([.year, .month], from: Date())) ?? Date()
                        if let prevStart = cal.date(byAdding: .month, value: -1, to: thisMonthStart),
                           let prevEnd = cal.date(byAdding: .day, value: -1, to: thisMonthStart) {
                            promptStartDate = prevStart
                            promptEndDate = prevEnd
                        }
                    }
                    datePresetChip("Last 3 Months") {
                        promptStartDate = Calendar.current.date(byAdding: .month, value: -3, to: Date()) ?? Date()
                        promptEndDate = Date()
                    }
                    datePresetChip("Current FY") {
                        let cal = Calendar.current
                        let fyStartYear = BankingCalculator.indianFYStartYear(for: Date(), calendar: cal)
                        promptStartDate = cal.date(from: DateComponents(year: fyStartYear, month: 4, day: 1)) ?? Date()
                        promptEndDate = Date()
                    }
                }
            }

            HStack(spacing: 12) {
                DatePicker("From", selection: $promptStartDate, displayedComponents: .date)
                    .labelsHidden()
                Text("to")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                DatePicker("To", selection: $promptEndDate, displayedComponents: .date)
                    .labelsHidden()
            }

            HStack(spacing: 10) {
                Button {
                    UIPasteboard.general.string = promptText
                    withAnimation {
                        showCopiedToast = true
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                        withAnimation {
                            showCopiedToast = false
                        }
                    }
                } label: {
                    Label("Copy LLM Prompt", systemImage: "doc.on.doc.fill")
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.accent)

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showPromptPreview.toggle()
                    }
                } label: {
                    Label(showPromptPreview ? "Hide" : "Preview", systemImage: showPromptPreview ? "eye.slash" : "eye")
                        .font(.caption.weight(.semibold))
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
            }

            if showPromptPreview {
                ScrollView {
                    Text(promptText)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 200)
                .padding(10)
                .background(Color(.systemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                )
            }
        }
        .padding(14)
        .background(AppTheme.accent.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(AppTheme.accent.opacity(0.2), lineWidth: 1)
        )
    }

    private func datePresetChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color(.systemBackground))
            .foregroundStyle(AppTheme.accent)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(AppTheme.accent.opacity(0.3), lineWidth: 1))
            .buttonStyle(.plain)
    }

    private var filePreviewBox: some View {
        let sampleRows = Array(fileRawGrid.prefix(50))
        return ScrollView([.horizontal, .vertical]) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(0..<sampleRows.count, id: \.self) { idx in
                    let isIgnored = idx < headerRowOffset
                    let isHeader = idx == headerRowOffset
                    HStack(spacing: 8) {
                        Text("R\(idx + 1)")
                            .font(.caption2.weight(.bold))
                            .frame(width: 34, alignment: .leading)
                            .foregroundStyle(isIgnored ? Color.gray : (isHeader ? AppTheme.accent : Color.secondary))
                        ForEach(0..<min(8, sampleRows[idx].count), id: \.self) { cIdx in
                            let val = sampleRows[idx][cIdx]
                            Text(val.isEmpty ? "-" : val)
                                .font(.caption2)
                                .lineLimit(1)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(isIgnored ? Color.gray.opacity(0.1) : (isHeader ? AppTheme.accent.opacity(0.12) : Color(.systemGray6)))
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                    }
                }
            }
        }
        .frame(maxHeight: 220)
        .padding(8)
        .background(Color(.systemGray6).opacity(0.4))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Step 2: Column & Type Mapping

    private var step2Mapping: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Map Statement Columns")
                    .font(.headline)
                Text("Match CSV/Excel columns cleanly. You can map a single Amount + Direction column, or separate Credit / Debit columns.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ForEach(0..<headerRow.count, id: \.self) { cIdx in
                let colName = headerRow[cIdx]
                let sampleVal = dataContentRows.first.flatMap { $0.indices.contains(cIdx) ? $0[cIdx] : nil } ?? ""

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(colName.isEmpty ? "Column \(cIdx + 1)" : colName)
                            .font(.subheadline.weight(.bold))
                        if !sampleVal.isEmpty {
                            Text("Sample: \(sampleVal)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    Picker("Target Field", selection: Binding(
                        get: { columnMappings[cIdx] ?? .ignore },
                        set: { newVal in
                            columnMappings[cIdx] = newVal
                            if newVal == .transactionType {
                                refreshTypeOverrides()
                            }
                        }
                    )) {
                        ForEach(BankImportField.allCases) { field in
                            Text(field.rawValue).tag(field)
                        }
                    }
                    .pickerStyle(.menu)
                }
                .padding(10)
                .background(Color(.systemGray6).opacity(0.55))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }

            if !uniqueRawTypeValues.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Verify Transaction Type Mappings")
                        .font(.headline)
                    Text("Review how types detected in your file map to PortfolioTracker Bank Transaction Types. You can also edit individual rows in the next step.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    let isCash = resolvedAccount?.isCashInHand == true || resolvedAccount?.accountType == .cash
                    ForEach(uniqueRawTypeValues, id: \.self) { rawVal in
                        let currentChoice = typeOverrides[rawVal] ?? BankStatementImportEngine.inferTransactionType(
                            rawType: rawVal,
                            description: "",
                            directionHint: nil
                        )

                        HStack {
                            Text(rawVal)
                                .font(.caption.weight(.bold))
                                .lineLimit(1)
                            Spacer()
                            Picker("Map to", selection: Binding(
                                get: { typeOverrides[rawVal] ?? currentChoice },
                                set: { typeOverrides[rawVal] = $0 }
                            )) {
                                Section("Credit (+ Balance)") {
                                    ForEach(BankTransactionType.manualCreditTypes(forCashAccount: isCash)) { t in
                                        Text(t.rawValue).tag(t)
                                    }
                                    Text(BankTransactionType.bankTransferIn.rawValue).tag(BankTransactionType.bankTransferIn)
                                }
                                Section("Debit (- Balance)") {
                                    ForEach(BankTransactionType.manualDebitTypes(forCashAccount: isCash)) { t in
                                        Text(t.rawValue).tag(t)
                                    }
                                    Text(BankTransactionType.bankTransferOut.rawValue).tag(BankTransactionType.bankTransferOut)
                                }
                                Section("Flexible") {
                                    Text(BankTransactionType.adjustment.rawValue).tag(BankTransactionType.adjustment)
                                }
                            }
                            .pickerStyle(.menu)
                        }
                        .padding(10)
                        .background(Color(.systemGray6).opacity(0.55))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
        }
    }

    // MARK: - Step 3: Review, Edit, & Duplicate Check

    private var step3ReviewAndDuplicates: some View {
        let newCount = parsedRows.filter { !$0.duplicateStatus.isDuplicate && $0.isValid }.count
        let dupCount = parsedRows.filter { $0.duplicateStatus.isDuplicate }.count
        let invalidCount = parsedRows.filter { !$0.isValid }.count
        let selectedCount = parsedRows.filter { $0.isSelected && $0.isValid }.count

        return VStack(alignment: .leading, spacing: 14) {
            if newCount == 0 && !parsedRows.isEmpty && invalidCount == 0 {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.title2)
                        .foregroundStyle(AppTheme.profit)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("All Transactions Already Imported")
                            .font(.headline)
                            .foregroundStyle(AppTheme.profit)
                        Text("Every valid statement entry in this file matches existing entries in \(resolvedAccount?.nickname ?? "this account").")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.profit.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            HStack(spacing: 10) {
                summaryBadge(title: "New Rows", count: newCount, color: AppTheme.profit)
                summaryBadge(title: "Duplicates", count: dupCount, color: AppTheme.warning)
                summaryBadge(title: "Invalid", count: invalidCount, color: AppTheme.loss)
            }

            // Selection Buttons (matching Asset Import)
            HStack(spacing: 8) {
                Button("Select All New") {
                    for i in parsedRows.indices where !parsedRows[i].duplicateStatus.isDuplicate && parsedRows[i].isValid {
                        parsedRows[i].isSelected = true
                    }
                }
                .font(.caption)
                .buttonStyle(.bordered)

                Button("Deselect All Duplicates") {
                    for i in parsedRows.indices where parsedRows[i].duplicateStatus.isDuplicate {
                        parsedRows[i].isSelected = false
                    }
                }
                .font(.caption)
                .buttonStyle(.bordered)

                Spacer()

                Text("\(selectedCount) / \(parsedRows.count)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(AppTheme.accent)
            }

            HStack {
                Text("Tap the edit icon on any row to adjust Type, Credit/Debit, Amount, or Description before importing.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Deselect All") {
                    for i in parsedRows.indices {
                        parsedRows[i].isSelected = false
                    }
                }
                .font(.caption2.weight(.semibold))
            }

            Divider()

            LazyVStack(spacing: 10) {
                ForEach($parsedRows) { $row in
                    parsedRowCard(row: $row)
                }
            }
        }
    }

    @ViewBuilder
    private func parsedRowCard(row: Binding<ParsedBankImportRow>) -> some View {
        let item = row.wrappedValue
        HStack(alignment: .top, spacing: 10) {
            Toggle("", isOn: row.isSelected)
                .labelsHidden()
                .tint(AppTheme.accent)
                .disabled(!item.isValid)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if let d = item.date {
                        Text(d.formatted(date: .abbreviated, time: .omitted))
                            .font(.subheadline.weight(.semibold))
                    } else {
                        Text("Invalid Date")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.loss)
                    }

                    Text(item.transactionType.rawValue)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background((item.entrySide == .credit ? AppTheme.profit : AppTheme.loss).opacity(0.12))
                        .foregroundStyle(item.entrySide == .credit ? AppTheme.profit : AppTheme.loss)
                        .clipShape(Capsule())

                    Spacer()

                    Text(item.duplicateStatus.badgeText)
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(item.duplicateStatus.badgeColor.opacity(0.15))
                        .foregroundStyle(item.duplicateStatus.badgeColor)
                        .clipShape(Capsule())
                }

                HStack {
                    Text(item.descriptionText.isEmpty ? item.transactionType.rawValue : item.descriptionText)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(2)

                    Spacer()

                    if let amt = item.amount {
                        Text("\(item.entrySide == .credit ? "+" : "-")\(amt.formattedINR())")
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(item.entrySide == .credit ? AppTheme.profit : AppTheme.loss)
                    } else {
                        Text("Invalid Amt")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(AppTheme.loss)
                    }
                }

                HStack(spacing: 6) {
                    Text(item.entrySide.rawValue)
                        .font(.caption2)
                        .foregroundStyle(item.entrySide == .credit ? AppTheme.profit : AppTheme.loss)
                        .fixedSize()

                    if item.tdsAmount > .zero {
                        Text("· TDS: \(item.tdsAmount.formattedINR())")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.warning)
                            .fixedSize()
                    }
                    if let ref = item.referenceNumber, !ref.isEmpty {
                        Text("· Ref: \(ref)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    if item.isPairedTransfer,
                       let cpId = item.counterpartyAccountId,
                       let cpAcc = activeAccounts.first(where: { $0.id == cpId }) {
                        let isOut = item.transactionType == .bankTransferOut
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.left.arrow.right.circle.fill")
                                .font(.caption2)
                                .foregroundStyle(.indigo)
                            Text(isOut ? "→ \(cpAcc.nickname)" : "← \(cpAcc.nickname)")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.indigo)
                                .lineLimit(1)
                            Text(item.linkedCounterpartyTransactionId != nil ? "(Linked)" : "(Paired)")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .fixedSize()
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.indigo.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }

                    Spacer(minLength: 4)

                    if activeAccounts.contains(where: { $0.id != resolvedAccount?.id }) {
                        Button {
                            rowEditorContext = RowEditorContext(row: item, startAsTransfer: true)
                        } label: {
                            Label("Transfer", systemImage: "arrow.left.arrow.right")
                                .font(.caption2.weight(.semibold))
                                .lineLimit(1)
                        }
                        .buttonStyle(.bordered)
                        .tint(item.isPairedTransfer ? .indigo : AppTheme.accentSecondary)
                        .controlSize(.mini)
                        .fixedSize(horizontal: true, vertical: false)
                    }

                    Button {
                        rowEditorContext = RowEditorContext(row: item, startAsTransfer: false)
                    } label: {
                        Label("Edit", systemImage: "pencil")
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .fixedSize(horizontal: true, vertical: false)
                }

                if let err = item.validationError {
                    Text("Error: \(err)")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.loss)
                }
            }
        }
        .padding(10)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(
                    item.duplicateStatus.isDuplicate
                        ? item.duplicateStatus.badgeColor.opacity(0.45)
                        : AppTheme.subtleBorder,
                    lineWidth: 1
                )
        )
    }

    private func summaryBadge(title: String, count: Int, color: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(count)")
                .font(.title3.weight(.bold))
                .foregroundStyle(color)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(color.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Bottom Bar

    private var bottomBar: some View {
        HStack {
            if currentStep > 1 {
                Button("Back") {
                    currentStep -= 1
                }
                .buttonStyle(.bordered)
            }

            Spacer()

            if currentStep < 3 {
                Button("Next Step") {
                    advanceStep()
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.accent)
                .disabled(selectedFileURL == nil || dataContentRows.isEmpty || resolvedAccount == nil)
            } else {
                let selectedRows = parsedRows.filter { $0.isSelected && $0.isValid }
                if selectedRows.isEmpty {
                    Button("Nothing to Import — Done") {
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.accent)
                } else {
                    Button {
                        showConfirmImportDialog = true
                    } label: {
                        if isImporting {
                            ProgressView()
                        } else {
                            Text("Confirm & Import (\(selectedRows.count))")
                                .fontWeight(.bold)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.profit)
                    .disabled(isImporting)
                }
            }
        }
        .padding()
        .background(Color(.systemBackground))
    }

    // MARK: - File Loading & Parsing Logic

    private func handleFileSelection(result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let shouldStop = url.startAccessingSecurityScopedResource()
            defer { if shouldStop { url.stopAccessingSecurityScopedResource() } }

            selectedFileURL = url
            selectedFileName = url.lastPathComponent

            let ext = url.pathExtension.lowercased()
            if ext == "xlsx" || ext == "xls" {
                sheetNames = XLSXParser.getSheetNames(fileURL: url)
                selectedSheetName = sheetNames.first ?? ""
                fileRawGrid = XLSXParser.parse(fileURL: url, sheetName: selectedSheetName)
            } else {
                sheetNames = []
                selectedSheetName = ""
                if let fileData = try? Data(contentsOf: url),
                   let content = String(data: fileData, encoding: .utf8)
                    ?? String(data: fileData, encoding: .ascii)
                    ?? String(data: fileData, encoding: .windowsCP1252) {
                    fileRawGrid = CSVParser.parse(content: content)
                }
            }

            detectInitialHeaderOffset()
        case .failure(let err):
            errorMessage = err.localizedDescription
        }
    }

    private func reloadSheetContent(sheetName: String) {
        guard let url = selectedFileURL else { return }
        let shouldStop = url.startAccessingSecurityScopedResource()
        defer { if shouldStop { url.stopAccessingSecurityScopedResource() } }
        fileRawGrid = XLSXParser.parse(fileURL: url, sheetName: sheetName)
        detectInitialHeaderOffset()
    }

    private func detectInitialHeaderOffset() {
        if let idx = fileRawGrid.firstIndex(where: { row in
            row.contains(where: { cell in
                let lower = cell.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return lower == "date" || lower.contains("txn date") || lower.contains("value date") || lower.contains("transaction date") || (lower.contains("description") && row.contains(where: { $0.lowercased().contains("amount") || $0.lowercased().contains("debit") || $0.lowercased().contains("credit") }))
            })
        }) {
            headerRowOffset = idx
        } else if let idx = fileRawGrid.firstIndex(where: { row in
            row.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        }) {
            headerRowOffset = idx
        } else {
            headerRowOffset = 0
        }
    }

    private func advanceStep() {
        if currentStep == 1 {
            autoDetectColumns()
            refreshTypeOverrides()
            currentStep = 2
        } else if currentStep == 2 {
            buildParsedRows()
            currentStep = 3
        }
    }

    private func autoDetectColumns() {
        columnMappings.removeAll()
        for cIdx in 0..<headerRow.count {
            let h = headerRow[cIdx].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if h.contains("date") {
                if !columnMappings.values.contains(.date) {
                    columnMappings[cIdx] = .date
                }
            } else if h == "type" || h.contains("tx type") || h.contains("transaction type") || h.contains("category") {
                columnMappings[cIdx] = .transactionType
            } else if h.contains("direction") || h == "side" || h == "dr/cr" || h == "cr/dr" || h == "drcr" {
                columnMappings[cIdx] = .direction
            } else if h.contains("tds") {
                columnMappings[cIdx] = .tds
            } else if (h.contains("credit") || h.contains("deposit")) && !h.contains("debit") && !h.contains("withdrawal") {
                columnMappings[cIdx] = .creditAmount
            } else if (h.contains("debit") || h.contains("withdrawal")) && !h.contains("credit") && !h.contains("deposit") {
                columnMappings[cIdx] = .debitAmount
            } else if h.contains("amount") || h == "value" || h == "amt" {
                if !columnMappings.values.contains(.amount) {
                    columnMappings[cIdx] = .amount
                }
            } else if h.contains("description") || h.contains("narration") || h.contains("particular") || h.contains("remark") || h.contains("detail") {
                columnMappings[cIdx] = .description
            } else if h.contains("ref") || h.contains("utr") || h.contains("chq") || h.contains("cheque") {
                columnMappings[cIdx] = .reference
            } else if h.contains("note") || h.contains("memo") {
                columnMappings[cIdx] = .notes
            }
        }
    }

    private func refreshTypeOverrides() {
        for rawVal in uniqueRawTypeValues where typeOverrides[rawVal] == nil {
            typeOverrides[rawVal] = BankStatementImportEngine.inferTransactionType(
                rawType: rawVal,
                description: "",
                directionHint: nil
            )
        }
    }

    private func buildParsedRows() {
        let dateCol = columnMappings.first(where: { $0.value == .date })?.key
        let typeCol = columnMappings.first(where: { $0.value == .transactionType })?.key
        let dirCol = columnMappings.first(where: { $0.value == .direction })?.key
        let amountCol = columnMappings.first(where: { $0.value == .amount })?.key
        let creditCol = columnMappings.first(where: { $0.value == .creditAmount })?.key
        let debitCol = columnMappings.first(where: { $0.value == .debitAmount })?.key
        let tdsCol = columnMappings.first(where: { $0.value == .tds })?.key
        let descCol = columnMappings.first(where: { $0.value == .description })?.key
        let refCol = columnMappings.first(where: { $0.value == .reference })?.key
        let notesCol = columnMappings.first(where: { $0.value == .notes })?.key

        var rows: [ParsedBankImportRow] = []

        for (idx, rawRow) in dataContentRows.enumerated() {
            guard !rawRow.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { continue }

            let cell: (Int?) -> String = { colIdx in
                guard let c = colIdx, rawRow.indices.contains(c) else { return "" }
                return rawRow[c].trimmingCharacters(in: .whitespacesAndNewlines)
            }

            var item = ParsedBankImportRow(rowIndex: idx + headerRowOffset + 2, rawData: rawRow)
            item.date = ImportEngine.parseDate(cell(dateCol))

            let rawType = cell(typeCol)
            let rawDir = cell(dirCol)
            let creditVal = BankStatementImportEngine.parseDecimal(cell(creditCol))
            let debitVal = BankStatementImportEngine.parseDecimal(cell(debitCol))
            let singleAmtVal = BankStatementImportEngine.parseDecimal(cell(amountCol))
            let descVal = cell(descCol)
            let refVal = cell(refCol)
            let notesVal = cell(notesCol)
            let tdsVal = BankStatementImportEngine.parseDecimal(cell(tdsCol)) ?? .zero

            let inferredSide = BankStatementImportEngine.inferDirection(
                rawType: rawType,
                rawDirection: rawDir.isEmpty ? nil : rawDir,
                creditAmt: creditVal,
                debitAmt: debitVal
            )

            let resolvedType: BankTransactionType = {
                if let mapped = typeOverrides[rawType] {
                    return mapped
                }
                return BankStatementImportEngine.inferTransactionType(
                    rawType: rawType,
                    description: descVal,
                    directionHint: inferredSide
                )
            }()

            let resolvedSide: LedgerEntrySide = {
                if resolvedType == .adjustment {
                    return inferredSide ?? .credit
                }
                if let hint = inferredSide {
                    // Respect explicit Cr/Dr column if type was generic
                    if rawType.isEmpty {
                        return hint
                    }
                }
                return resolvedType.defaultSide
            }()

            let resolvedAmount: Decimal? = {
                if let a = singleAmtVal, a > .zero {
                    return a
                }
                if let cr = creditVal, cr > .zero {
                    return cr
                }
                if let dr = debitVal, dr > .zero {
                    return dr
                }
                return nil
            }()

            item.rawTypeString = rawType
            item.transactionType = resolvedType
            item.entrySide = resolvedSide
            item.amount = resolvedAmount
            item.tdsAmount = max(.zero, tdsVal)
            item.descriptionText = descVal.isEmpty ? resolvedType.rawValue : descVal
            item.referenceNumber = refVal.isEmpty ? nil : refVal
            item.notes = notesVal.isEmpty ? nil : notesVal

            if item.date == nil {
                item.validationError = "Missing or invalid date"
                item.isSelected = false
            } else if resolvedAmount == nil || (resolvedAmount ?? .zero) <= .zero {
                item.validationError = "Missing or non-positive amount"
                item.isSelected = false
            } else if item.transactionType.isTransfer,
                      let inferredCp = BankStatementImportEngine.inferCounterpartyAccount(
                        description: item.descriptionText,
                        notes: item.notes,
                        currentAccountId: resolvedAccount?.id,
                        otherAccounts: activeAccounts
                      ) {
                let existingMatches = BankStatementImportEngine.findMatchingUnlinkedCounterpartyTransactions(
                    for: item,
                    in: inferredCp
                )
                if let match = existingMatches.first {
                    item.counterpartyAccountId = inferredCp.id
                    item.linkedCounterpartyTransactionId = match.id
                }
            }

            rows.append(item)
        }

        let existing = resolvedAccount?.transactions ?? []
        parsedRows = BankStatementImportEngine.detectDuplicates(rows: rows, existingTransactions: existing)
    }

    private func rerunDuplicateDetection() {
        let existing = resolvedAccount?.transactions ?? []
        // Preserve manual selection on non-duplicates while re-evaluating duplicate flags
        let previousSelection = Dictionary(uniqueKeysWithValues: parsedRows.map { ($0.id, $0.isSelected) })
        var updated = BankStatementImportEngine.detectDuplicates(rows: parsedRows, existingTransactions: existing)
        for i in updated.indices {
            if updated[i].isValid && !updated[i].duplicateStatus.isDuplicate {
                updated[i].isSelected = previousSelection[updated[i].id] ?? true
            }
        }
        parsedRows = updated
    }

    // MARK: - Final Import & Undo

    private func executeFinalImport() {
        guard let account = resolvedAccount else {
            errorMessage = "Please select a target bank account."
            return
        }

        isImporting = true
        var report = BankPostImportReport(accountName: account.displayTitle)
        report.skippedDuplicateCount = parsedRows.filter { !$0.isSelected && $0.duplicateStatus.isDuplicate }.count

        let isCash = account.isCashInHand || account.accountType == .cash
        var createdTransactions: [BankTransaction] = []

        do {
            for row in parsedRows where row.isSelected && row.isValid {
                guard let txDate = row.date, let amt = row.amount, amt > .zero else { continue }
                let createdTx: BankTransaction

                if row.isPairedTransfer,
                   let cpId = row.counterpartyAccountId,
                   let counterparty = activeAccounts.first(where: { $0.id == cpId }),
                   counterparty.id != account.id {
                    if let existingPeerId = row.linkedCounterpartyTransactionId,
                       let peerTx = counterparty.transactions.first(where: { $0.id == existingPeerId && $0.transferGroupId == nil }) {
                        createdTx = try BankingService.recordBankTransaction(
                            account: account,
                            type: row.transactionType,
                            amount: amt,
                            date: txDate,
                            description: row.descriptionText.isEmpty ? row.transactionType.rawValue : row.descriptionText,
                            referenceNumber: row.referenceNumber,
                            notes: row.notes,
                            in: modelContext
                        )
                        let groupID = UUID()
                        let prevPeerTypeRaw = peerTx.transactionTypeRaw
                        let stamp = Date().formatted(date: .abbreviated, time: .shortened)
                        createdTx.transferGroupId = groupID
                        createdTx.counterpartyAccountId = counterparty.id
                        peerTx.transferGroupId = groupID
                        peerTx.counterpartyAccountId = account.id
                        peerTx.transactionType = (createdTx.entrySide == .debit) ? .bankTransferIn : .bankTransferOut
                        if (peerTx.referenceNumber?.isEmpty ?? true), let ref = row.referenceNumber {
                            peerTx.referenceNumber = ref
                        }
                        peerTx.auditLog = (peerTx.auditLog ?? "") + "\nPaired with \(account.displayTitle) on \(stamp)"
                        peerTx.account?.updatedAt = Date()
                        report.linkedExistingTransfers.append(
                            LinkedExistingTransferUndoRecord(
                                importedTxId: createdTx.id,
                                existingPeerTxId: peerTx.id,
                                previousPeerTypeRaw: prevPeerTypeRaw
                            )
                        )
                        report.pairedTransferCount += 1
                    } else {
                        let isOut = (row.transactionType == .bankTransferOut || row.entrySide == .debit)
                        let sourceAcc = isOut ? account : counterparty
                        let destAcc = isOut ? counterparty : account
                        let pair = try BankingService.transferBetweenAccounts(
                            from: sourceAcc,
                            to: destAcc,
                            amount: amt,
                            date: txDate,
                            referenceNumber: row.referenceNumber,
                            notes: row.notes,
                            in: modelContext
                        )
                        createdTx = isOut ? pair.debit : pair.credit
                        let cleanDesc = row.descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !cleanDesc.isEmpty &&
                           cleanDesc.caseInsensitiveCompare(BankTransactionType.bankTransferOut.rawValue) != .orderedSame &&
                           cleanDesc.caseInsensitiveCompare(BankTransactionType.bankTransferIn.rawValue) != .orderedSame {
                            createdTx.txDescription = cleanDesc
                        }
                        report.pairedTransferCount += 1
                    }
                } else if row.transactionType == .interestCredit && !isCash {
                    let result = try BankingService.recordSavingsInterest(
                        account: account,
                        grossInterest: amt,
                        tdsAmount: row.tdsAmount,
                        creditDate: txDate,
                        incomeType: .savingsInterest,
                        referenceNumber: row.referenceNumber,
                        notes: row.notes ?? (row.descriptionText.isEmpty ? nil : row.descriptionText),
                        in: modelContext
                    )
                    if !row.descriptionText.isEmpty {
                        result.transaction.txDescription = row.descriptionText
                    }
                    createdTx = result.transaction
                } else {
                    createdTx = try BankingService.recordBankTransaction(
                        account: account,
                        type: row.transactionType,
                        amount: amt,
                        date: txDate,
                        description: row.descriptionText.isEmpty ? row.transactionType.rawValue : row.descriptionText,
                        referenceNumber: row.referenceNumber,
                        notes: row.notes,
                        entrySideOverride: row.transactionType == .adjustment ? row.entrySide : nil,
                        in: modelContext
                    )
                }

                createdTransactions.append(createdTx)
                report.totalImportedCount += 1

                let netAmt = createdTx.amount
                if createdTx.entrySide == .credit {
                    report.creditCount += 1
                    report.totalCreditAmount += netAmt
                } else {
                    report.debitCount += 1
                    report.totalDebitAmount += netAmt
                }

                let typeKey = createdTx.transactionType.rawValue
                report.typeCounts[typeKey, default: 0] += 1
                report.typeTotals[typeKey, default: .zero] += netAmt
            }

            try modelContext.save()
            report.insertedTransactionIDs = createdTransactions.map(\.id)
            report.updatedAccountBalance = account.currentBalance
            isImporting = false
            postImportReport = report
        } catch {
            // Rollback any partial creations on error
            unlinkExistingTransfers(report.linkedExistingTransfers, importedTransactions: createdTransactions)
            for tx in createdTransactions {
                try? BankingService.deleteBankTransaction(tx, in: modelContext)
            }
            isImporting = false
            errorMessage = "Import failed: \(error.localizedDescription)"
        }
    }

    private func undoImport(report: BankPostImportReport) {
        let targetIDs = Set(report.insertedTransactionIDs)
        guard !targetIDs.isEmpty else {
            postImportReport = nil
            return
        }

        let matches = (resolvedAccount?.transactions ?? []).filter { targetIDs.contains($0.id) }
        unlinkExistingTransfers(report.linkedExistingTransfers, importedTransactions: matches)
        for tx in matches {
            try? BankingService.deleteBankTransaction(tx, in: modelContext)
        }
        try? modelContext.save()
        postImportReport = nil
        rerunDuplicateDetection()
        currentStep = 3
    }

    private func unlinkExistingTransfers(_ links: [LinkedExistingTransferUndoRecord], importedTransactions: [BankTransaction]) {
        for link in links {
            if let importedTx = importedTransactions.first(where: { $0.id == link.importedTxId }) {
                importedTx.transferGroupId = nil
                importedTx.counterpartyAccountId = nil
            }
            for acc in activeAccounts {
                if let existingPeer = acc.transactions.first(where: { $0.id == link.existingPeerTxId }) {
                    existingPeer.transferGroupId = nil
                    existingPeer.counterpartyAccountId = nil
                    existingPeer.transactionTypeRaw = link.previousPeerTypeRaw
                    acc.updatedAt = Date()
                    break
                }
            }
        }
    }
}

// MARK: - Inline Row Editor Before Import

private struct EditParsedBankImportRowSheet: View {
    @Environment(\.dismiss) private var dismiss

    let originalRow: ParsedBankImportRow
    let currentAccount: BankAccount?
    let otherAccounts: [BankAccount]
    let onSave: (ParsedBankImportRow) -> Void

    @State private var date: Date
    @State private var txType: BankTransactionType
    @State private var entrySide: LedgerEntrySide
    @State private var amountStr: String
    @State private var tdsStr: String
    @State private var descriptionText: String
    @State private var referenceNumber: String
    @State private var notes: String
    @State private var isTransferMode: Bool
    @State private var counterpartyAccountId: UUID?
    @State private var linkedCounterpartyTransactionId: UUID?

    init(
        row: ParsedBankImportRow,
        currentAccount: BankAccount?,
        otherAccounts: [BankAccount],
        startAsTransfer: Bool = false,
        onSave: @escaping (ParsedBankImportRow) -> Void
    ) {
        self.originalRow = row
        self.currentAccount = currentAccount
        self.otherAccounts = otherAccounts
        self.onSave = onSave

        _date = State(initialValue: row.date ?? Date())
        let transferInitially = startAsTransfer || row.isPairedTransfer || row.transactionType.isTransfer
        let initialType: BankTransactionType = {
            if transferInitially && !row.transactionType.isTransfer {
                return row.entrySide == .credit ? .bankTransferIn : .bankTransferOut
            }
            return row.transactionType
        }()
        _txType = State(initialValue: initialType)
        _entrySide = State(initialValue: (initialType == .adjustment) ? row.entrySide : initialType.defaultSide)
        _amountStr = State(initialValue: row.amount.map { "\($0)" } ?? "")
        _tdsStr = State(initialValue: "\(row.tdsAmount)")
        _descriptionText = State(initialValue: row.descriptionText)
        _referenceNumber = State(initialValue: row.referenceNumber ?? "")
        _notes = State(initialValue: row.notes ?? "")

        let inferredCp = BankStatementImportEngine.inferCounterpartyAccount(
            description: row.descriptionText,
            notes: row.notes,
            currentAccountId: currentAccount?.id,
            otherAccounts: otherAccounts
        )
        let cpId = (startAsTransfer && row.counterpartyAccountId == nil)
            ? (inferredCp?.id ?? otherAccounts.first?.id)
            : row.counterpartyAccountId
        let initialTransferMode = startAsTransfer || row.isPairedTransfer
        var initialLinkedPeerId = row.linkedCounterpartyTransactionId
        if initialTransferMode, initialLinkedPeerId == nil,
           let targetCpId = cpId,
           let cpAcc = otherAccounts.first(where: { $0.id == targetCpId }),
           let rowAmt = row.amount, rowAmt > .zero {
            var probe = row
            probe.date = row.date ?? Date()
            probe.transactionType = initialType
            probe.entrySide = (initialType == .adjustment) ? row.entrySide : initialType.defaultSide
            probe.amount = rowAmt
            initialLinkedPeerId = BankStatementImportEngine.findMatchingUnlinkedCounterpartyTransactions(for: probe, in: cpAcc).first?.id
        }
        _isTransferMode = State(initialValue: initialTransferMode)
        _counterpartyAccountId = State(initialValue: cpId)
        _linkedCounterpartyTransactionId = State(initialValue: initialLinkedPeerId)
    }

    private var isCashAccount: Bool {
        currentAccount?.isCashInHand == true || currentAccount?.accountType == .cash
    }

    private var validAmount: Decimal? {
        guard let d = BankStatementImportEngine.parseDecimal(amountStr), d > .zero else { return nil }
        return d
    }

    private var selectedCounterparty: BankAccount? {
        guard let cpId = counterpartyAccountId else { return nil }
        return otherAccounts.first { $0.id == cpId }
    }

    private var candidateExistingMatches: [BankTransaction] {
        guard isTransferMode, let counterparty = selectedCounterparty, let amt = validAmount else { return [] }
        var probe = originalRow
        probe.date = date
        probe.transactionType = txType
        probe.entrySide = (txType == .adjustment) ? entrySide : txType.defaultSide
        probe.amount = amt
        return BankStatementImportEngine.findMatchingUnlinkedCounterpartyTransactions(for: probe, in: counterparty)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Inter-Bank Transfer") {
                    if otherAccounts.isEmpty {
                        Text("Add another Bank Account or Cash Wallet to link this entry as an Inter-Bank Transfer.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Toggle("Make Inter-Bank Transfer", isOn: $isTransferMode)
                            .tint(.indigo)

                        if isTransferMode {
                            Picker("Transfer Direction", selection: $txType) {
                                Text("Transfer Out (This → Other)").tag(BankTransactionType.bankTransferOut)
                                Text("Transfer In (Other → This)").tag(BankTransactionType.bankTransferIn)
                            }
                            .pickerStyle(.segmented)

                            Picker("Other Account", selection: $counterpartyAccountId) {
                                ForEach(otherAccounts) { acc in
                                    Text("\(acc.displayTitle) (\(acc.maskedAccountNumber))")
                                        .tag(acc.id as UUID?)
                                }
                            }

                            if let cp = selectedCounterparty, let amt = validAmount {
                                let isOut = txType == .bankTransferOut
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Both Accounts Will Reflect This Transfer:")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.indigo)
                                    Text("• \(currentAccount?.nickname ?? "Current"): \(isOut ? "-" : "+")\(amt.formattedINR()) (\(isOut ? "Transfer Out" : "Transfer In"))")
                                        .font(.caption2)
                                        .foregroundStyle(isOut ? AppTheme.loss : AppTheme.profit)
                                    Text("• \(cp.nickname): \(isOut ? "+" : "-")\(amt.formattedINR()) (\(isOut ? "Transfer In" : "Transfer Out"))")
                                        .font(.caption2)
                                        .foregroundStyle(isOut ? AppTheme.profit : AppTheme.loss)
                                }
                                .padding(.vertical, 4)
                            }

                            if !candidateExistingMatches.isEmpty {
                                Picker("Counterparty Handling", selection: $linkedCounterpartyTransactionId) {
                                    Text("Create New Entry in Other Bank").tag(nil as UUID?)
                                    ForEach(candidateExistingMatches) { match in
                                        Text("Link Existing: \(match.transactionDate.formatted(date: .abbreviated, time: .omitted)) · \(match.txDescription)")
                                            .tag(match.id as UUID?)
                                    }
                                }
                                Text("Matching unlinked entry found in \(selectedCounterparty?.nickname ?? "other bank"). You can pair with it directly so balances aren't double-counted.")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("Row #\(originalRow.rowIndex)") {
                    DatePicker("Transaction Date", selection: $date, displayedComponents: .date)

                    if !isTransferMode {
                        Picker("Type", selection: $txType) {
                            Section("Credit (+ Balance)") {
                                ForEach(BankTransactionType.manualCreditTypes(forCashAccount: isCashAccount)) { t in
                                    Label(t.rawValue, systemImage: t.icon).tag(t)
                                }
                                Label(BankTransactionType.bankTransferIn.rawValue, systemImage: BankTransactionType.bankTransferIn.icon)
                                    .tag(BankTransactionType.bankTransferIn)
                            }
                            Section("Debit (- Balance)") {
                                ForEach(BankTransactionType.manualDebitTypes(forCashAccount: isCashAccount)) { t in
                                    Label(t.rawValue, systemImage: t.icon).tag(t)
                                }
                                Label(BankTransactionType.bankTransferOut.rawValue, systemImage: BankTransactionType.bankTransferOut.icon)
                                    .tag(BankTransactionType.bankTransferOut)
                            }
                            Section("Flexible") {
                                Label(BankTransactionType.adjustment.rawValue, systemImage: BankTransactionType.adjustment.icon)
                                    .tag(BankTransactionType.adjustment)
                            }
                        }

                        if txType == .adjustment {
                            Picker("Direction", selection: $entrySide) {
                                Text("Credit (+ Balance)").tag(LedgerEntrySide.credit)
                                Text("Debit (- Balance)").tag(LedgerEntrySide.debit)
                            }
                            .pickerStyle(.segmented)
                        } else {
                            LabeledContent("Effect on Balance") {
                                Text(txType.defaultSide == .credit ? "Credit (+ Balance)" : "Debit (- Balance)")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(txType.defaultSide == .credit ? AppTheme.profit : AppTheme.loss)
                            }
                        }
                    } else {
                        LabeledContent("Effect on Current Account") {
                            Text(txType == .bankTransferIn ? "Credit (+ Balance)" : "Debit (- Balance)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(txType == .bankTransferIn ? AppTheme.profit : AppTheme.loss)
                        }
                    }

                    TextField(txType == .interestCredit ? "Gross Interest Amount (₹)" : "Amount (₹)", text: $amountStr)
                        .keyboardType(.decimalPad)

                    if !isTransferMode && txType == .interestCredit && !isCashAccount {
                        TextField("TDS Deducted (₹)", text: $tdsStr)
                            .keyboardType(.decimalPad)
                    }
                }

                Section("Description & Reference") {
                    TextField("Description", text: $descriptionText)
                    TextField("Reference / UTR # (Optional)", text: $referenceNumber)
                    TextField("Notes (Optional)", text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                }
            }
            .navigationTitle("Edit Statement Row")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        var copy = originalRow
                        copy.date = date
                        copy.transactionType = txType
                        copy.entrySide = (txType == .adjustment) ? entrySide : txType.defaultSide
                        copy.amount = validAmount
                        copy.tdsAmount = isTransferMode ? .zero : max(.zero, BankStatementImportEngine.parseDecimal(tdsStr) ?? .zero)
                        let cleanDesc = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
                        copy.descriptionText = cleanDesc.isEmpty ? txType.rawValue : cleanDesc
                        let cleanRef = referenceNumber.trimmingCharacters(in: .whitespacesAndNewlines)
                        copy.referenceNumber = cleanRef.isEmpty ? nil : cleanRef
                        let cleanNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
                        copy.notes = cleanNotes.isEmpty ? nil : cleanNotes
                        if isTransferMode, let cpId = counterpartyAccountId {
                            copy.counterpartyAccountId = cpId
                            copy.linkedCounterpartyTransactionId = candidateExistingMatches.contains(where: { $0.id == linkedCounterpartyTransactionId })
                                ? linkedCounterpartyTransactionId
                                : nil
                        } else {
                            copy.counterpartyAccountId = nil
                            copy.linkedCounterpartyTransactionId = nil
                        }
                        copy.validationError = nil
                        copy.isSelected = true
                        onSave(copy)
                        dismiss()
                    }
                    .bold()
                    .disabled(validAmount == nil || (isTransferMode && counterpartyAccountId == nil))
                }
            }
            .onChange(of: isTransferMode) { _, enabled in
                if enabled {
                    if !txType.isTransfer {
                        txType = (entrySide == .credit) ? .bankTransferIn : .bankTransferOut
                    }
                    if counterpartyAccountId == nil {
                        let inferred = BankStatementImportEngine.inferCounterpartyAccount(
                            description: descriptionText,
                            notes: notes,
                            currentAccountId: currentAccount?.id,
                            otherAccounts: otherAccounts
                        )
                        counterpartyAccountId = inferred?.id ?? otherAccounts.first?.id
                    }
                    if linkedCounterpartyTransactionId == nil {
                        linkedCounterpartyTransactionId = candidateExistingMatches.first?.id
                    }
                } else {
                    counterpartyAccountId = nil
                    linkedCounterpartyTransactionId = nil
                    if txType == .bankTransferOut {
                        txType = .withdrawal
                    } else if txType == .bankTransferIn {
                        txType = .deposit
                    }
                }
            }
            .onChange(of: counterpartyAccountId) { _, _ in
                linkedCounterpartyTransactionId = isTransferMode ? candidateExistingMatches.first?.id : nil
            }
            .onChange(of: txType) { oldVal, newVal in
                if newVal != .adjustment {
                    entrySide = newVal.defaultSide
                }
                if descriptionText.trimmingCharacters(in: .whitespacesAndNewlines) == oldVal.rawValue {
                    descriptionText = newVal.rawValue
                }
                if isTransferMode && !newVal.isTransfer {
                    isTransferMode = false
                    counterpartyAccountId = nil
                    linkedCounterpartyTransactionId = nil
                }
            }
        }
    }
}

// MARK: - Post-Import Summary Sheet with Undo

private struct BankImportResultSummarySheet: View {
    let report: BankPostImportReport
    let onDone: () -> Void
    let onUndo: () -> Void

    @State private var showUndoConfirmation = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 46))
                            .foregroundStyle(AppTheme.profit)
                        Text("Statement Import Complete")
                            .font(.title2.weight(.bold))
                        Text(report.accountName)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        metricCard(
                            title: "Imported Entries",
                            value: "\(report.totalImportedCount) Rows",
                            subtitle: {
                                var parts: [String] = []
                                if report.pairedTransferCount > 0 {
                                    parts.append("\(report.pairedTransferCount) paired transfer(s)")
                                }
                                if report.skippedDuplicateCount > 0 {
                                    parts.append("\(report.skippedDuplicateCount) dup(s) skipped")
                                }
                                return parts.isEmpty ? "All added cleanly" : parts.joined(separator: " · ")
                            }(),
                            color: AppTheme.accent
                        )
                        metricCard(
                            title: "Updated Balance",
                            value: report.updatedAccountBalance.formattedINR(),
                            subtitle: "Current Balance",
                            color: .indigo
                        )
                        metricCard(
                            title: "Total Credits",
                            value: "+\(report.totalCreditAmount.formattedINR())",
                            subtitle: "\(report.creditCount) Credit(s)",
                            color: AppTheme.profit
                        )
                        metricCard(
                            title: "Total Debits",
                            value: "-\(report.totalDebitAmount.formattedINR())",
                            subtitle: "\(report.debitCount) Debit(s)",
                            color: AppTheme.loss
                        )
                    }

                    if !report.typeCounts.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Breakdown by Type")
                                .font(.headline)
                            ForEach(report.typeCounts.keys.sorted(), id: \.self) { typeName in
                                HStack {
                                    Text(typeName)
                                        .font(.caption.weight(.medium))
                                    Spacer()
                                    Text("\(report.typeCounts[typeName] ?? 0)×")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text((report.typeTotals[typeName] ?? .zero).formattedINR())
                                        .font(.caption.weight(.bold))
                                        .monospacedDigit()
                                }
                                Divider()
                            }
                        }
                        .padding(14)
                        .background(Color(.systemGray6).opacity(0.6))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }

                    // Prominent Undo Import Card (matching Asset Import)
                    Button(role: .destructive) {
                        showUndoConfirmation = true
                    } label: {
                        HStack {
                            Image(systemName: "arrow.uturn.backward.circle.fill")
                                .font(.title3)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Undo Import")
                                    .font(.subheadline.weight(.bold))
                                Text("Remove all \(report.totalImportedCount) imported entries & return to review")
                                    .font(.caption2)
                            }
                            Spacer()
                        }
                        .padding()
                        .background(AppTheme.loss.opacity(0.1))
                        .foregroundStyle(AppTheme.loss)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(AppTheme.loss.opacity(0.3), lineWidth: 1)
                        )
                    }
                }
                .padding()
            }
            .navigationTitle("Import Summary")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Undo", role: .destructive) {
                        showUndoConfirmation = true
                    }
                    .foregroundStyle(AppTheme.loss)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: onDone)
                        .bold()
                }
            }
            .confirmationDialog("Undo Import?", isPresented: $showUndoConfirmation, titleVisibility: .visible) {
                Button("Undo Import & Remove \(report.totalImportedCount) Entries", role: .destructive) {
                    onUndo()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will delete all \(report.totalImportedCount) statement entry/entries added in this import and recalculate your bank balance.")
            }
        }
    }

    private func metricCard(title: String, value: String, subtitle: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.headline.weight(.bold))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(subtitle)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
