//
//  IndividualCmpFetchSheet.swift
//  PortfolioTracker
//
//  Created by Antigravity on 12/11/26.
//

import SwiftUI
import SwiftData

struct IndividualCmpFetchSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    
    let asset: Asset
    
    @State private var isLoading: Bool = true
    @State private var fetchResult: CmpFetchResult? = nil
    @State private var showSuccessAlert: Bool = false
    
    private var symbol: String {
        asset.externalCmpSymbol.isEmpty ? asset.ticker : asset.externalCmpSymbol
    }
    
    private var categoryCurrency: String {
        asset.category?.currencyCode ?? "INR"
    }
    
    private var currencySymbol: String {
        switch categoryCurrency.uppercased() {
        case "USD": return "$"
        case "INR": return "₹"
        case "EUR": return "€"
        case "GBP": return "£"
        default: return "\(categoryCurrency) "
        }
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if isLoading {
                    VStack(spacing: 16) {
                        ProgressView()
                            .controlSize(.large)
                        Text("Fetching latest CMP for \(asset.name)...")
                            .font(.headline)
                        if !symbol.isEmpty {
                            Text("Symbol: \(symbol)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let result = fetchResult {
                    if result.isSuccess, let newPrice = result.price {
                        ScrollView {
                            VStack(spacing: 20) {
                                // Header Card
                                VStack(spacing: 8) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 44))
                                        .foregroundStyle(AppTheme.gain)
                                    
                                    Text("Latest CMP Retrieved")
                                        .font(.title3.weight(.bold))
                                    
                                    Text(asset.name)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                    
                                    if !symbol.isEmpty {
                                        Text(symbol)
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Color(.secondarySystemFill))
                                            .clipShape(Capsule())
                                    }
                                }
                                .padding(.top, 10)
                                
                                // Price Comparison Box
                                VStack(spacing: 16) {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("Current Stored CMP")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            Text("\(currencySymbol)\(String(format: "%.2f", asset.currentPrice))")
                                                .font(.title3.weight(.semibold))
                                        }
                                        Spacer()
                                        Image(systemName: "arrow.right")
                                            .font(.headline)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        VStack(alignment: .trailing, spacing: 4) {
                                            Text("Latest Fetched CMP")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            Text("\(currencySymbol)\(String(format: "%.2f", newPrice))")
                                                .font(.title3.weight(.bold))
                                                .foregroundStyle(AppTheme.gain)
                                        }
                                    }
                                    .padding()
                                    .background(Color(.secondarySystemBackground))
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    
                                    // Change Metrics
                                    let diff = newPrice - asset.currentPrice
                                    let pct = asset.currentPrice > 0 ? (diff / asset.currentPrice) * 100.0 : 0.0
                                    
                                    HStack {
                                        Text("Price Difference:")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        HStack(spacing: 4) {
                                            Image(systemName: diff >= 0 ? "arrow.up.right" : "arrow.down.right")
                                            Text("\(diff >= 0 ? "+" : "")\(currencySymbol)\(String(format: "%.2f", diff)) (\(String(format: "%.2f", pct))%)")
                                        }
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(diff >= 0 ? AppTheme.gain : AppTheme.loss)
                                    }
                                    .padding(.horizontal, 4)
                                    
                                    Divider()
                                    
                                    // Metadata
                                    VStack(spacing: 8) {
                                        HStack {
                                            Text("Price Date")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            Spacer()
                                            Text(result.priceDate?.formatted(date: .abbreviated, time: .shortened) ?? (result.priceDateString ?? "Price date unavailable"))
                                                .font(.caption.weight(.medium))
                                        }
                                        
                                        HStack {
                                            Text("Retrieved At")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            Spacer()
                                            Text(result.retrievedAt.formatted(date: .abbreviated, time: .standard))
                                                .font(.caption.weight(.medium))
                                        }
                                        
                                        if let pName = asset.category?.cmpConfig.providerName, !pName.isEmpty {
                                            HStack {
                                                Text("Provider")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                Spacer()
                                                Text(pName)
                                                    .font(.caption.weight(.medium))
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 4)
                                }
                                .padding()
                                .modifier(AppTheme.cardStyle())
                                .padding(.horizontal)
                                
                                Text("Clicking 'Apply CMP' will update the asset price without modifying any transaction history or quantities.")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 24)
                            }
                        }
                    } else {
                        // Error Card
                        VStack(spacing: 16) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 44))
                                .foregroundStyle(AppTheme.loss)
                            
                            Text("CMP Retrieval Failed")
                                .font(.title3.weight(.bold))
                            
                            Text(result.errorMessage ?? "An error occurred while fetching the price.")
                                .font(.body)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal)
                            
                            if let code = result.httpStatusCode {
                                Text("HTTP Status: \(code)")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(AppTheme.loss.opacity(0.12))
                                    .foregroundStyle(AppTheme.loss)
                                    .clipShape(Capsule())
                            }
                            
                            Button("Retry") {
                                executeFetch()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(AppTheme.accent)
                            .padding(.top, 10)
                        }
                        .padding()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .navigationTitle("Fetch Latest CMP")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                
                if let res = fetchResult, res.isSuccess, let newPrice = res.price {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Apply CMP") {
                            applyPrice(newPrice: newPrice, priceDate: res.priceDate, retrievedAt: res.retrievedAt)
                            dismiss()
                        }
                        .fontWeight(.bold)
                    }
                }
            }
            .onAppear {
                executeFetch()
            }
        }
    }
    
    private func executeFetch() {
        isLoading = true
        fetchResult = nil
        
        Task {
            let res = await CmpDataService.shared.fetchCmpForAsset(asset)
            await MainActor.run {
                self.fetchResult = res
                self.isLoading = false
            }
        }
    }
    
    private func applyPrice(newPrice: Double, priceDate: Date?, retrievedAt: Date) {
        guard newPrice > 0 else { return }
        asset.currentPrice = newPrice
        if let pDate = priceDate {
            asset.externalCmpDate = pDate
        }
        asset.cmpLastRetrievedAt = retrievedAt
        asset.category?.lastUpdatedDate = Date()
        
        try? modelContext.save()
    }
}
