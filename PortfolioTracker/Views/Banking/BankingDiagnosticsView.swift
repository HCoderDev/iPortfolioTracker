//
//  BankingDiagnosticsView.swift
//  PortfolioTracker
//

import SwiftUI

struct BankingDiagnosticsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var isRunning = false
    @State private var bankingReports: [BankingModuleTests.TestReport] = []
    @State private var cmpReports: [CmpAutoUpdaterTests.TestReport] = []
    
    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Banking, FD & Regression Test Suite")
                        .font(.headline)
                    Text("Runs in-memory SwiftData ledger tests for Bank Accounts, Transfers, Cumulative & Non-Cumulative FDs, Closure/Renewal Idempotency, Indian FY boundaries, and existing PortfolioMetrics/FIFO regressions.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    
                    Button {
                        runAll()
                    } label: {
                        HStack {
                            if isRunning {
                                ProgressView().controlSize(.small)
                                Text("Running Suites...")
                            } else {
                                Image(systemName: "play.circle.fill")
                                Text("Run All Automated Tests")
                            }
                        }
                        .fontWeight(.bold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.accent)
                    .disabled(isRunning)
                }
                .padding(.vertical, 4)
            }
            
            if !bankingReports.isEmpty {
                let passed = bankingReports.filter(\.passed).count
                Section("Banking & Portfolio Integration (\(passed)/\(bankingReports.count) Passed)") {
                    ForEach(bankingReports) { report in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: report.passed ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(report.passed ? AppTheme.profit : AppTheme.loss)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(report.name)
                                    .font(.subheadline.weight(.semibold))
                                Text(report.message)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            
            if !cmpReports.isEmpty {
                let passed = cmpReports.filter(\.passed).count
                Section("Existing CMP Auto Updater Suite (\(passed)/\(cmpReports.count) Passed)") {
                    ForEach(cmpReports, id: \.name) { report in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: report.passed ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(report.passed ? AppTheme.profit : AppTheme.loss)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(report.name)
                                    .font(.subheadline.weight(.semibold))
                                Text(report.message)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Diagnostics & Tests")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .onAppear {
            if bankingReports.isEmpty {
                runAll()
            }
        }
    }
    
    private func runAll() {
        isRunning = true
        Task {
            let bRes = await BankingModuleTests.runAllTests()
            let cRes = await CmpAutoUpdaterTests.runAllTests()
            await MainActor.run {
                self.bankingReports = bRes
                self.cmpReports = cRes
                self.isRunning = false
            }
        }
    }
}
