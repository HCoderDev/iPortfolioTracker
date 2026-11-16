//
//  CategoryCmpConfigSheet.swift
//  PortfolioTracker
//
//  Created by Antigravity on 12/11/26.
//

import SwiftUI
import SwiftData

struct CategoryCmpConfigSheet: View {
    @Environment(\.dismiss) private var dismiss
    
    let category: Category
    
    @State private var config: CategoryCmpConfig
    @State private var sampleSymbol: String = ""
    @State private var isTesting: Bool = false
    @State private var testResult: CmpFetchResult? = nil
    @State private var showResponsePreview: Bool = false
    @State private var activePreset: String = "Custom"
    
    init(category: Category) {
        self.category = category
        _config = State(initialValue: category.cmpConfig)
    }
    
    var body: some View {
        NavigationStack {
            Form {
                // MARK: - Enable & Presets Section
                Section {
                    Toggle("Enable CMP Auto Update", isOn: $config.isEnabled)
                        .tint(AppTheme.accent)
                    
                    VStack(alignment: .leading, spacing: 8) {
                        Text("1-Tap Configuration Presets")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        
                        HStack(spacing: 8) {
                            Button {
                                config = .yahooFinance
                                sampleSymbol = (category.currencyCode == "USD" || category.name.localizedCaseInsensitiveContains("US")) ? "NVDA" : "RELIANCE.NS"
                                activePreset = "Yahoo Finance"
                                testResult = nil
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "chart.line.uptrend.xyaxis")
                                    Text("Yahoo Finance")
                                }
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(activePreset == "Yahoo Finance" ? AppTheme.accent : Color(.secondarySystemFill))
                                .foregroundStyle(activePreset == "Yahoo Finance" ? .white : .primary)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            
                            Button {
                                config = .mfapi
                                sampleSymbol = "122639"
                                activePreset = "MFAPI"
                                testResult = nil
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "building.columns.fill")
                                    Text("MFAPI (Mutual Funds)")
                                }
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(activePreset == "MFAPI" ? AppTheme.accent : Color(.secondarySystemFill))
                                .foregroundStyle(activePreset == "MFAPI" ? .white : .primary)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Provider Activation")
                } footer: {
                    Text("Select a preset or configure a custom financial market API provider for '\(category.name)'.")
                }
                
                // MARK: - API Endpoint Details
                Section("API Endpoint Configuration") {
                    TextField("Provider Name (e.g. Yahoo Finance)", text: $config.providerName)
                    
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Base URL Template (use {symbol} placeholder)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("https://...", text: $config.baseURL)
                            .keyboardType(.URL)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .font(.system(size: 13, design: .monospaced))
                    }
                    
                    HStack {
                        Text("Symbol Placeholder")
                        Spacer()
                        TextField("{symbol}", text: $config.symbolPlaceholder)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 100)
                            .font(.system(size: 13, design: .monospaced))
                    }
                    
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Request Headers (JSON Dictionary)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextEditor(text: $config.headersJSON)
                            .frame(height: 60)
                            .font(.system(size: 12, design: .monospaced))
                    }
                }
                
                // MARK: - JSON Path Extraction
                Section("Response Extraction Paths") {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("CMP JSON Path")
                                .fontWeight(.medium)
                            Text("*Required")
                                .font(.caption2)
                                .foregroundStyle(.red)
                        }
                        TextField("e.g. chart.result[0].meta.regularMarketPrice", text: $config.cmpJsonPath)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .font(.system(size: 13, design: .monospaced))
                    }
                    
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Date JSON Path (Optional)")
                        TextField("e.g. chart.result[0].meta.regularMarketTime", text: $config.dateJsonPath)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .font(.system(size: 13, design: .monospaced))
                    }
                    
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Date Format (Optional for string dates)")
                        TextField("e.g. dd-MM-yyyy (leave blank for epoch)", text: $config.dateFormat)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .font(.system(size: 13, design: .monospaced))
                    }
                    
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Currency JSON Path (Optional)")
                        TextField("e.g. chart.result[0].meta.currency", text: $config.currencyJsonPath)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .font(.system(size: 13, design: .monospaced))
                    }
                }
                
                // MARK: - Request Options
                Section("Network & Reliability Settings") {
                    Stepper("Timeout: \(config.timeoutSeconds) seconds", value: $config.timeoutSeconds, in: 3...60)
                    Stepper("Retries on failure: \(config.retryCount)", value: $config.retryCount, in: 0...3)
                }
                
                // MARK: - Test Configuration Section
                Section("Test API Configuration") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Verify endpoint and JSON extraction using a test symbol before saving:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        
                        HStack(spacing: 8) {
                            TextField("Sample Symbol (e.g. RELIANCE.NS, NVDA, 122639)", text: $sampleSymbol)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.characters)
                                .font(.system(size: 14))
                            
                            Button {
                                runTest()
                            } label: {
                                if isTesting {
                                    ProgressView()
                                        .controlSize(.small)
                                } else {
                                    HStack(spacing: 4) {
                                        Image(systemName: "play.circle.fill")
                                        Text("Test")
                                    }
                                    .fontWeight(.semibold)
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(AppTheme.accent)
                            .disabled(isTesting || sampleSymbol.trimmingCharacters(in: .whitespaces).isEmpty || config.baseURL.isEmpty || config.cmpJsonPath.isEmpty)
                        }
                    }
                    
                    if let result = testResult {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: result.isSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                    .foregroundStyle(result.isSuccess ? AppTheme.gain : AppTheme.loss)
                                Text(result.isSuccess ? "Test Successful" : "Test Failed")
                                    .fontWeight(.bold)
                                    .foregroundStyle(result.isSuccess ? AppTheme.gain : AppTheme.loss)
                                Spacer()
                                if let code = result.httpStatusCode {
                                    Text("HTTP \(code)")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(result.isSuccess ? AppTheme.gain.opacity(0.12) : AppTheme.loss.opacity(0.12))
                                        .foregroundStyle(result.isSuccess ? AppTheme.gain : AppTheme.loss)
                                        .clipShape(Capsule())
                                }
                            }
                            
                            if result.isSuccess {
                                Divider()
                                HStack {
                                    Text("Extracted CMP:")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text("\(result.currency ?? category.currencyCode) \(String(format: "%.4f", result.price ?? 0.0))")
                                        .font(.callout.weight(.bold))
                                        .foregroundStyle(AppTheme.gain)
                                }
                                
                                HStack {
                                    Text("Price Date:")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(result.priceDate?.formatted(date: .abbreviated, time: .shortened) ?? (result.priceDateString ?? "Unavailable"))
                                        .font(.caption.weight(.medium))
                                }
                                
                                if let curr = result.currency {
                                    HStack {
                                        Text("Currency:")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Text(curr)
                                            .font(.caption.weight(.medium))
                                    }
                                }
                            } else if let errorMsg = result.errorMessage {
                                Text(errorMsg)
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.loss)
                            }
                            
                            if let preview = result.rawResponsePreview, !preview.isEmpty {
                                DisclosureGroup("Inspect Raw Response JSON", isExpanded: $showResponsePreview) {
                                    ScrollView(.horizontal) {
                                        Text(preview)
                                            .font(.system(size: 10, design: .monospaced))
                                            .padding(6)
                                            .background(Color(.tertiarySystemFill))
                                            .clipShape(RoundedRectangle(cornerRadius: 6))
                                    }
                                    .frame(maxHeight: 180)
                                }
                                .font(.caption.weight(.medium))
                            }
                        }
                        .padding(10)
                        .background(result.isSuccess ? AppTheme.gain.opacity(0.06) : AppTheme.loss.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            .navigationTitle("CMP Auto Update Config")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                        dismiss()
                    }
                }
            }
            .onAppear {
                if sampleSymbol.isEmpty {
                    if config.baseURL.contains("mfapi") {
                        sampleSymbol = "122639"
                        activePreset = "MFAPI"
                    } else if config.baseURL.contains("yahoo") {
                        sampleSymbol = (category.currencyCode == "USD" || category.name.localizedCaseInsensitiveContains("US")) ? "NVDA" : "RELIANCE.NS"
                        activePreset = "Yahoo Finance"
                    } else {
                        // Pick first asset with external symbol or ticker as sample
                        if let firstAsset = category.assets.first(where: { !$0.externalCmpSymbol.isEmpty || !$0.ticker.isEmpty }) {
                            sampleSymbol = firstAsset.externalCmpSymbol.isEmpty ? firstAsset.ticker : firstAsset.externalCmpSymbol
                        }
                    }
                }
            }
        }
    }
    
    private func runTest() {
        let cleanSymbol = sampleSymbol.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanSymbol.isEmpty else { return }
        
        isTesting = true
        testResult = nil
        
        Task {
            let res = await CmpDataService.shared.testConfiguration(config: config, sampleSymbol: cleanSymbol)
            await MainActor.run {
                self.testResult = res
                self.isTesting = false
            }
        }
    }
    
    private func save() {
        category.cmpConfig = config
    }
}
