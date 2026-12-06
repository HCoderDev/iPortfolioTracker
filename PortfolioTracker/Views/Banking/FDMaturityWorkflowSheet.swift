//
//  FDMaturityWorkflowSheet.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData

struct FDMaturityWorkflowSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    
    let fixedDeposit: FixedDeposit
    let initialPremature: Bool
    
    @State private var selectedInstruction: FDMaturityInstructionType = .closeFD
    @State private var executionDate: Date
    @State private var isPremature: Bool
    @State private var penaltyRateStr = "1.00"
    @State private var tdsAmountStr = "0"
    @State private var manualMaturityStr = ""
    @State private var useManualMaturityOverride = false
    
    // Renewal options
    @State private var newFDName = ""
    @State private var newRateStr = ""
    @State private var newTenureYears = 1
    @State private var newTenureMonths = 0
    @State private var newTenureDays = 0
    @State private var newInterestType: FDInterestType = .cumulative
    @State private var newCompounding: InterestFrequency = .quarterly
    @State private var newPayoutFrequency: FDPayoutFrequency = .atMaturity
    @State private var newConvention: FDCalculationConvention = .indianQuarterly
    @State private var notes = ""
    
    // Confirmation step
    @State private var showConfirmationScreen = false
    @State private var errorMessage: String?
    
    init(fixedDeposit: FixedDeposit, initialPremature: Bool = false) {
        self.fixedDeposit = fixedDeposit
        self.initialPremature = initialPremature
        _isPremature = State(initialValue: initialPremature)
        _executionDate = State(initialValue: initialPremature ? Date() : max(Date(), fixedDeposit.maturityDate))
    }
    
    private var parsedPenalty: Decimal {
        Decimal(string: penaltyRateStr.trimmingCharacters(in: .whitespaces)) ?? Decimal.zero
    }
    
    private var parsedTDS: Decimal {
        Decimal(string: tdsAmountStr.trimmingCharacters(in: .whitespaces)) ?? Decimal.zero
    }
    
    private var parsedManualMaturity: Decimal? {
        guard useManualMaturityOverride else { return nil }
        return Decimal(string: manualMaturityStr.trimmingCharacters(in: .whitespaces))
    }
    
    private var parsedNewRate: Decimal? {
        Decimal(string: newRateStr.trimmingCharacters(in: .whitespaces))
    }
    
    private var confirmationSummary: FDMaturityConfirmationSummary {
        BankingService.buildMaturityConfirmationSummary(
            fd: fixedDeposit,
            instructionType: selectedInstruction,
            executionDate: executionDate,
            isPremature: isPremature,
            penaltyRatePercent: parsedPenalty,
            tdsAmount: parsedTDS,
            manualMaturityOverride: parsedManualMaturity,
            newRate: parsedNewRate,
            newTenureYears: newTenureYears,
            newTenureMonths: newTenureMonths,
            newTenureDays: newTenureDays
        )
    }
    
    var body: some View {
        NavigationStack {
            if showConfirmationScreen {
                confirmationView
            } else {
                configurationForm
            }
        }
    }
    
    private var configurationForm: some View {
        Form {
            Section("Fixed Deposit") {
                LabeledContent("FD", value: fixedDeposit.displayName)
                LabeledContent("Linked Account", value: fixedDeposit.bankAccount?.displayTitle ?? "—")
                LabeledContent("Principal", value: fixedDeposit.principalAmount.formattedINR())
                LabeledContent("Maturity Date", value: fixedDeposit.maturityDate.formatted(date: .abbreviated, time: .omitted))
            }
            
            Section("Select Maturity Instruction") {
                ForEach(FDMaturityInstructionType.allCases) { option in
                    Button {
                        selectedInstruction = option
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: selectedInstruction == option ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selectedInstruction == option ? AppTheme.accent : .secondary)
                                .font(.title3)
                            
                            VStack(alignment: .leading, spacing: 3) {
                                Text(option.rawValue)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.primary)
                                Text(option.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }
            }
            
            if selectedInstruction != .manualDecision {
                Section("Settlement & Adjustments") {
                    DatePicker("Execution Date", selection: $executionDate, displayedComponents: .date)
                    
                    Toggle("Premature Closure", isOn: $isPremature)
                        .tint(AppTheme.warning)
                    
                    if isPremature {
                        TextField("Premature Penalty (% p.a., e.g. 1.00)", text: $penaltyRateStr)
                            .keyboardType(.decimalPad)
                    }
                    
                    TextField("TDS Deducted at Maturity (₹)", text: $tdsAmountStr)
                        .keyboardType(.decimalPad)
                    
                    Toggle("Override Bank Maturity Amount Manually", isOn: $useManualMaturityOverride)
                    if useManualMaturityOverride {
                        TextField("Actual Bank Maturity Amount (₹)", text: $manualMaturityStr)
                            .keyboardType(.decimalPad)
                    }
                }
            }
            
            if selectedInstruction == .renewPrincipalOnly || selectedInstruction == .renewPrincipalAndInterest {
                Section("New Fixed Deposit Configuration") {
                    TextField("New FD Name (Optional)", text: $newFDName)
                    TextField("New Interest Rate (% p.a.)", text: $newRateStr)
                        .keyboardType(.decimalPad)
                    Stepper("Tenure Years: \(newTenureYears)", value: $newTenureYears, in: 0...30)
                    Stepper("Tenure Months: \(newTenureMonths)", value: $newTenureMonths, in: 0...11)
                    Stepper("Tenure Days: \(newTenureDays)", value: $newTenureDays, in: 0...364)
                    
                    Picker("New Interest Type", selection: $newInterestType) {
                        ForEach(FDInterestType.allCases) { t in
                            Text(t.rawValue).tag(t)
                        }
                    }
                    if newInterestType == .cumulative {
                        Picker("Compounding", selection: $newCompounding) {
                            ForEach(InterestFrequency.allCases) { f in
                                Text(f.rawValue).tag(f)
                            }
                        }
                    } else {
                        Picker("Payout Frequency", selection: $newPayoutFrequency) {
                            ForEach(FDPayoutFrequency.allCases.filter { $0 != .atMaturity }) { f in
                                Text(f.rawValue).tag(f)
                            }
                        }
                    }
                    Picker("Convention", selection: $newConvention) {
                        ForEach(FDCalculationConvention.allCases) { c in
                            Text(c.rawValue).tag(c)
                        }
                    }
                }
            }
            
            Section("Notes") {
                TextField("Optional remarks", text: $notes)
            }
        }
        .navigationTitle("FD Maturity Instruction")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Review & Confirm") {
                    showConfirmationScreen = true
                }
                .bold()
            }
        }
        .onAppear {
            newRateStr = "\(fixedDeposit.interestRate)"
            newTenureYears = fixedDeposit.tenureYears
            newTenureMonths = fixedDeposit.tenureMonths
            newTenureDays = fixedDeposit.tenureDays
            newInterestType = fixedDeposit.interestType
            newCompounding = fixedDeposit.compoundingFrequency
            newPayoutFrequency = fixedDeposit.payoutFrequency
            newConvention = fixedDeposit.calculationConvention
            manualMaturityStr = "\(fixedDeposit.effectiveExpectedMaturityAmount)"
        }
    }
    
    private var confirmationView: some View {
        let summary = confirmationSummary
        return Form {
            Section("Confirm Maturity Action") {
                LabeledContent("Instruction", value: summary.instructionType.rawValue)
                LabeledContent("Execution Date", value: summary.executionDate.formatted(date: .abbreviated, time: .omitted))
                if summary.isPremature {
                    LabeledContent("Closure Mode", value: "Premature (Penalty \(parsedPenalty.doubleValue.formatted2)%)")
                }
            }
            
            Section("Financial Breakdown") {
                LabeledContent("Original Principal", value: summary.originalPrincipal.formattedINR())
                LabeledContent("Interest Earned", value: summary.totalInterestEarned.formattedINR())
                if summary.tdsDeducted > 0 {
                    LabeledContent("TDS Deducted", value: summary.tdsDeducted.formattedINR())
                }
                LabeledContent("Total Maturity Amount", value: summary.totalMaturityAmount.formattedINR())
                    .fontWeight(.bold)
            }
            
            Section("Cash & Portfolio Impact") {
                LabeledContent("Credited to Bank Balance", value: summary.amountCreditedToBank.formattedINR())
                    .foregroundStyle(summary.amountCreditedToBank > 0 ? AppTheme.profit : .secondary)
                LabeledContent("Reinvested in New FD", value: summary.amountReinvested.formattedINR())
                    .foregroundStyle(summary.amountReinvested > 0 ? AppTheme.accent : .secondary)
                LabeledContent("Interest Logged to Passive Income", value: summary.unrecognizedInterestToLog.formattedINR())
            }
            
            if let newP = summary.newFDPrincipal,
               let newR = summary.newFDInterestRate,
               let newT = summary.newFDTenureSummary,
               let newM = summary.newFDMaturityDate {
                Section("New Renewed FD Details") {
                    LabeledContent("New Principal", value: newP.formattedINR())
                    LabeledContent("New Interest Rate", value: "\(newR.doubleValue.formatted2)% p.a.")
                    LabeledContent("New Tenure", value: newT)
                    LabeledContent("New Maturity Date", value: newM.formatted(date: .abbreviated, time: .omitted))
                }
            }
            
            Section {
                Button {
                    executeConfirmed()
                } label: {
                    Text(summary.instructionType == .manualDecision ? "Defer & Move to Awaiting Instructions" : "Confirm & Execute Instruction")
                        .fontWeight(.bold)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(summary.instructionType == .manualDecision ? AppTheme.warning : AppTheme.accent)
            }
        }
        .navigationTitle("Confirmation")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Back") {
                    showConfirmationScreen = false
                }
            }
        }
        .alert("Execution Error", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }
    
    private func executeConfirmed() {
        do {
            _ = try BankingService.executeFDMaturityInstruction(
                fd: fixedDeposit,
                instructionType: selectedInstruction,
                executionDate: executionDate,
                isPremature: isPremature,
                penaltyRatePercent: parsedPenalty,
                tdsAmount: parsedTDS,
                manualMaturityOverride: parsedManualMaturity,
                newFDName: newFDName.isEmpty ? nil : newFDName,
                newRate: parsedNewRate,
                newTenureYears: newTenureYears,
                newTenureMonths: newTenureMonths,
                newTenureDays: newTenureDays,
                newInterestType: newInterestType,
                newCompounding: newCompounding,
                newPayoutFrequency: newPayoutFrequency,
                newConvention: newConvention,
                notes: notes.isEmpty ? nil : notes,
                in: modelContext
            )
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
