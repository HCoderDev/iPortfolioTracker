//
//  AssetLastUpdatedCard.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData

extension Date {
    /// Compact human-readable date label (Today, Yesterday, "13 Dec", or "13 Dec 25").
    var minimalFreshnessText: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(self) {
            return "Today"
        } else if calendar.isDateInYesterday(self) {
            return "Yesterday"
        } else if calendar.component(.year, from: self) == calendar.component(.year, from: Date()) {
            return formatted(.dateTime.day().month(.abbreviated))
        } else {
            return formatted(.dateTime.day().month(.abbreviated).year(.twoDigits))
        }
    }
}

extension Asset {
    /// Minimalistic human-readable representation of when this asset was last updated.
    var lastUpdatedMinimalText: String {
        lastUpdatedDate?.minimalFreshnessText ?? "Not set"
    }
    
    /// Freshness tint color for the minimalistic last-updated indicator.
    var lastUpdatedMinimalColor: Color {
        guard let date = lastUpdatedDate else { return .secondary }
        let days = Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 0
        if days <= 7 {
            return AppTheme.profit
        } else if days <= 30 {
            return AppTheme.accent
        } else {
            return AppTheme.warning
        }
    }
}

/// Minimalistic inline or capsule badge showing when an individual asset was last updated.
struct AssetLastUpdatedBadge: View {
    let asset: Asset
    var prefix: String = "Updated:"
    var compactPill: Bool = false
    
    var body: some View {
        let text = asset.lastUpdatedMinimalText
        let color = asset.lastUpdatedMinimalColor
        let labelText = prefix.isEmpty ? text : "\(prefix) \(text)"
        
        if compactPill {
            HStack(spacing: 3) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 8.5))
                Text(labelText)
                    .font(.system(size: 9.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.1))
            .clipShape(Capsule())
        } else {
            HStack(spacing: 3) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 9))
                Text(labelText)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(color)
        }
    }
}

/// Reusable data freshness card allowing users to view, set, or clear `asset.lastUpdatedDate` on any individual asset.
struct AssetLastUpdatedCard: View {
    let asset: Asset
    
    @State private var showUpdateDatePicker = false
    @State private var customDateInput = Date()
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.subheadline)
                .foregroundStyle(AppTheme.accent)
                .frame(width: 32, height: 32)
                .background(AppTheme.accent.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            
            VStack(alignment: .leading, spacing: 2) {
                Text("LAST UPDATED")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                
                if let updatedDate = asset.lastUpdatedDate {
                    Text(updatedDate.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                } else {
                    Text("Not set yet")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            
            Spacer()
            
            Menu {
                Button {
                    asset.lastUpdatedDate = Date()
                } label: {
                    Label("Mark Updated Today", systemImage: "checkmark.circle.fill")
                }
                
                Button {
                    customDateInput = asset.lastUpdatedDate ?? Date()
                    showUpdateDatePicker = true
                } label: {
                    Label("Choose Specific Date...", systemImage: "calendar")
                }
                
                if asset.lastUpdatedDate != nil {
                    Button(role: .destructive) {
                        asset.lastUpdatedDate = nil
                    } label: {
                        Label("Clear Updated Date", systemImage: "xmark.circle")
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text("Update Date")
                        .font(.caption.weight(.semibold))
                    Image(systemName: "chevron.down")
                        .font(.caption2)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(AppTheme.accent.opacity(0.12))
                .foregroundStyle(AppTheme.accent)
                .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .modifier(AppTheme.cardStyle())
        .sheet(isPresented: $showUpdateDatePicker) {
            NavigationStack {
                Form {
                    Section("Select Data Updated Date") {
                        DatePicker(
                            "Updated Up To",
                            selection: $customDateInput,
                            displayedComponents: [.date, .hourAndMinute]
                        )
                        
                        Button {
                            customDateInput = Date()
                        } label: {
                            HStack {
                                Image(systemName: "clock.arrow.circlepath")
                                Text("Set to Current Date & Time")
                            }
                            .font(.caption.weight(.semibold))
                        }
                    }
                }
                .navigationTitle("Update Asset Date")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showUpdateDatePicker = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            asset.lastUpdatedDate = customDateInput
                            showUpdateDatePicker = false
                        }
                    }
                }
            }
        }
    }
}
