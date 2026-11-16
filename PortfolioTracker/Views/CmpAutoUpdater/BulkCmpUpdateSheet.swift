//
//  BulkCmpUpdateSheet.swift
//  PortfolioTracker
//
//  Created by Antigravity on 12/11/26.
//

import SwiftUI
import SwiftData

struct BulkCmpUpdateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    
    let category: Category
    
    @StateObject private var processor = BulkCmpProcessor()
    @State private var showAppliedAlert: Bool = false
    @State private var appliedSummary: String = ""
    
    private var categoryCurrency: String {
        category.currencyCode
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
            VStack(spacing: 0) {
                if processor.isRunning {
                    progressViewSection
                } else {
                    resultsViewSection
                }
            }
            .navigationTitle("Bulk CMP Update")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if processor.isRunning {
                        Button("Cancel") {
                            processor.cancel()
                        }
                        .tint(AppTheme.loss)
                    } else {
                        Button("Close") {
                            dismiss()
                        }
                    }
                }
                
                if !processor.isRunning && processor.successfulCount > 0 {
                    ToolbarItem(placement: .confirmationAction) {
                        Menu {
                            Button {
                                executeApply(onlySelected: false)
                            } label: {
                                Label("Apply All Successful (\(processor.successfulCount))", systemImage: "checkmark.circle.fill")
                            }
                            
                            Button {
                                executeApply(onlySelected: true)
                            } label: {
                                Label("Apply Selected (\(processor.selectedCount))", systemImage: "checklist")
                            }
                            .disabled(processor.selectedCount == 0)
                        } label: {
                            HStack(spacing: 4) {
                                Text("Apply")
                                Image(systemName: "chevron.down")
                            }
                            .fontWeight(.bold)
                        }
                    }
                }
            }
            .alert("CMP Updates Applied", isPresented: $showAppliedAlert) {
                Button("Done", role: .cancel) {
                    dismiss()
                }
            } message: {
                Text(appliedSummary)
            }
            .task {
                await processor.startBulkUpdate(for: category)
            }
        }
    }
    
    // MARK: - 1. Progress View Section
    
    private var progressViewSection: some View {
        VStack(spacing: 24) {
            Spacer()
            
            VStack(spacing: 12) {
                ProgressView(value: processor.progress.percentage, total: 100.0)
                    .progressViewStyle(.linear)
                    .tint(AppTheme.accent)
                    .scaleEffect(y: 2.0)
                    .padding(.horizontal, 24)
                
                HStack {
                    Text("\(Int(processor.progress.percentage))%")
                        .font(.caption.bold())
                        .foregroundStyle(AppTheme.accent)
                    Spacer()
                    Text("\(processor.progress.processed) of \(processor.progress.total) processed")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 24)
            }
            
            // Status Card
            VStack(spacing: 10) {
                if !processor.progress.currentAssetName.isEmpty {
                    VStack(spacing: 4) {
                        Text("CURRENTLY PROCESSING")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.2)
                            .foregroundStyle(.secondary)
                        
                        Text(processor.progress.currentAssetName)
                            .font(.title3.weight(.bold))
                            .lineLimit(1)
                        
                        if !processor.progress.currentSymbol.isEmpty {
                            Text(processor.progress.currentSymbol)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color(.secondarySystemFill))
                                .clipShape(Capsule())
                        }
                    }
                }
                
                Text(processor.progress.statusText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }
            .padding()
            .frame(maxWidth: .infinity)
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal)
            
            // Real-time Counters Grid
            HStack(spacing: 12) {
                counterPill(title: "Successful", count: processor.progress.successful, color: AppTheme.gain)
                counterPill(title: "Failed", count: processor.progress.failed, color: AppTheme.loss)
                counterPill(title: "Ignored", count: processor.progress.ignored, color: .secondary)
            }
            .padding(.horizontal)
            
            Spacer()
            
            Button(role: .destructive) {
                processor.cancel()
            } label: {
                HStack {
                    Image(systemName: "xmark.circle.fill")
                    Text("Stop Operation")
                }
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity)
                .padding()
                .background(AppTheme.loss.opacity(0.12))
                .foregroundStyle(AppTheme.loss)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .padding(.horizontal)
            .padding(.bottom, 20)
        }
    }
    
    // MARK: - 2. Results View Section
    
    private var resultsViewSection: some View {
        VStack(spacing: 0) {
            // Metrics Summary Bar
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    counterPill(title: "Successful", count: processor.successfulCount, color: AppTheme.gain)
                    counterPill(title: "Failed", count: processor.failedCount, color: AppTheme.loss)
                    counterPill(title: "Ignored", count: processor.ignoredCount, color: .secondary)
                }
                .padding(.horizontal)
                .padding(.top, 12)
                
                // Filter Segmented Control
                Picker("Filter Results", selection: $processor.selectedFilter) {
                    Text("All (\(processor.items.count))").tag(BulkCmpProcessor.BulkCmpFilter.all)
                    Text("Success (\(processor.successfulCount))").tag(BulkCmpProcessor.BulkCmpFilter.successful)
                    Text("Failed (\(processor.failedCount))").tag(BulkCmpProcessor.BulkCmpFilter.failed)
                    Text("Ignored (\(processor.ignoredCount))").tag(BulkCmpProcessor.BulkCmpFilter.ignored)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
            }
            .padding(.bottom, 8)
            .background(Color(.secondarySystemBackground))
            
            // Selection Helper Header (when in All or Successful)
            if processor.successfulCount > 0 {
                HStack {
                    Text("\(processor.selectedCount) of \(processor.successfulCount) selected for update")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Select All") {
                        processor.selectAllSuccessful()
                    }
                    .font(.caption.weight(.bold))
                    
                    Text("•")
                        .foregroundStyle(.secondary)
                    
                    Button("Deselect All") {
                        processor.deselectAll()
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal)
                .padding(.vertical, 6)
                .background(Color(.tertiarySystemBackground))
            }
            
            // Results List
            if processor.filteredItems.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "tray")
                        .font(.system(size: 36))
                        .foregroundStyle(.secondary)
                    Text("No assets in this filter")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            } else {
                List {
                    ForEach(processor.filteredItems) { item in
                        resultRow(item)
                    }
                }
                .listStyle(.plain)
            }
            
            // Bottom Action Bar
            if processor.successfulCount > 0 {
                VStack(spacing: 8) {
                    Divider()
                    HStack(spacing: 12) {
                        Button {
                            executeApply(onlySelected: true)
                        } label: {
                            HStack {
                                Image(systemName: "checkmark.square.fill")
                                Text("Apply Selected (\(processor.selectedCount))")
                            }
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(processor.selectedCount > 0 ? AppTheme.accent : Color.gray.opacity(0.3))
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .disabled(processor.selectedCount == 0)
                        
                        Button {
                            executeApply(onlySelected: false)
                        } label: {
                            HStack {
                                Image(systemName: "checkmark.circle.fill")
                                Text("Apply All (\(processor.successfulCount))")
                            }
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(AppTheme.gain)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 8)
                }
                .background(Color(.systemBackground))
            }
        }
    }
    
    // MARK: - Row Component
    
    private func resultRow(_ item: BulkCmpItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            // Checkbox for Successful items
            if item.status == .success {
                Button {
                    processor.toggleItemSelection(item)
                } label: {
                    Image(systemName: item.isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(item.isSelected ? AppTheme.accent : .secondary)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            } else {
                Image(systemName: item.status == .failed ? "xmark.circle.fill" : "minus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(item.status == .failed ? AppTheme.loss : Color.gray.opacity(0.5))
                    .padding(.top, 2)
            }
            
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.asset.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    
                    if !item.symbol.isEmpty {
                        Text(item.symbol)
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color(.secondarySystemFill))
                            .clipShape(Capsule())
                    }
                    
                    Spacer()
                    
                    statusBadge(item.status)
                }
                
                if item.status == .success, let newPrice = item.retrievedPrice {
                    HStack(spacing: 8) {
                        Text("Old: \(currencySymbol)\(String(format: "%.2f", item.existingPrice))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 8))
                            .foregroundStyle(.secondary)
                        Text("New: \(currencySymbol)\(String(format: "%.2f", newPrice))")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(AppTheme.gain)
                        
                        if let diff = item.priceDiff, let pct = item.percentChange, abs(diff) > 0.0001 {
                            Text("\(diff >= 0 ? "+" : "")\(String(format: "%.1f", pct))%")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(diff >= 0 ? AppTheme.gain : AppTheme.loss)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background((diff >= 0 ? AppTheme.gain : AppTheme.loss).opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                    }
                    
                    HStack(spacing: 8) {
                        Text("Date: \(item.formattedPriceDate)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        
                        if let rTime = item.retrievedAt {
                            Text("•")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                            Text("Retrieved \(rTime.formatted(date: .omitted, time: .shortened))")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                    }
                } else if let errorMsg = item.errorMessage {
                    Text(errorMsg)
                        .font(.caption)
                        .foregroundStyle(item.status == .failed ? AppTheme.loss : .secondary)
                }
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            if item.status == .success {
                processor.toggleItemSelection(item)
            }
        }
    }
    
    // MARK: - Subview Helpers
    
    private func counterPill(title: String, count: Int, color: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(count)")
                .font(.subheadline.bold())
                .foregroundStyle(color)
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
    
    private func statusBadge(_ status: BulkCmpStatus) -> some View {
        let (bg, fg): (Color, Color) = {
            switch status {
            case .pending: return (.gray.opacity(0.12), .gray)
            case .processing: return (AppTheme.accent.opacity(0.12), AppTheme.accent)
            case .success: return (AppTheme.gain.opacity(0.15), AppTheme.gain)
            case .failed: return (AppTheme.loss.opacity(0.15), AppTheme.loss)
            case .ignored: return (.secondary.opacity(0.12), .secondary)
            }
        }()
        
        return Text(status.rawValue.uppercased())
            .font(.system(size: 8, weight: .bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(bg)
            .foregroundStyle(fg)
            .clipShape(Capsule())
    }
    
    // MARK: - Action
    
    private func executeApply(onlySelected: Bool) {
        let counts = processor.applyResults(
            onlySelected: onlySelected,
            category: category,
            modelContext: modelContext
        )
        appliedSummary = "Successfully Updated: \(counts.applied) Assets\nSkipped: \(counts.skipped) Assets\nFailed to Update: \(counts.failed) Assets"
        showAppliedAlert = true
    }
}
