//
//  CmpDiagnosticsView.swift
//  PortfolioTracker
//
//  Created by Antigravity on 12/11/26.
//

import SwiftUI

struct CmpDiagnosticsView: View {
    @State private var isRunning = false
    @State private var testReports: [CmpAutoUpdaterTests.TestReport] = []
    @State private var allPassed = false
    
    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text("CMP Auto Updater Automated Test Suite")
                        .font(.headline)
                    Text("Executes unit & integration tests covering Yahoo Finance & MFAPI JSON extraction, SSRF security validation, URL substitution, retry logic, and sequential bulk updates.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    
                    Button {
                        runTests()
                    } label: {
                        HStack {
                            if isRunning {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Running Tests...")
                            } else {
                                Image(systemName: "play.circle.fill")
                                Text(testReports.isEmpty ? "Run Automated Tests" : "Re-run Tests")
                            }
                        }
                        .fontWeight(.bold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.accent)
                    .disabled(isRunning)
                }
                .padding(.vertical, 4)
            }
            
            if !testReports.isEmpty {
                Section("Test Suite Results (\(testReports.filter { $0.passed }.count)/\(testReports.count) Passed)") {
                    ForEach(testReports, id: \.name) { report in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: report.passed ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(report.passed ? AppTheme.gain : AppTheme.loss)
                                .font(.title3)
                                .padding(.top, 2)
                            
                            VStack(alignment: .leading, spacing: 4) {
                                Text(report.name)
                                    .font(.subheadline.weight(.semibold))
                                Text(report.message)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .navigationTitle("CMP Tests & Diagnostics")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if testReports.isEmpty {
                runTests()
            }
        }
    }
    
    private func runTests() {
        isRunning = true
        Task {
            let results = await CmpAutoUpdaterTests.runAllTests()
            await MainActor.run {
                self.testReports = results
                self.allPassed = results.allSatisfy { $0.passed }
                self.isRunning = false
            }
        }
    }
}
