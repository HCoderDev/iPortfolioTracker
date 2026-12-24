//
//  SubCategoryAllocationSheet.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData

struct SubCategoryAllocationSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    
    @Query(sort: \Category.name) private var categories: [Category]
    @Query(sort: \Asset.name) private var allAssets: [Asset]
    @Query(sort: \Currency.code) private var currencies: [Currency]
    
    @State private var selectedCategory: Category?
    @State private var showEditTargetsSheet = false
    @State private var showManageSubCategoriesSheet = false
    @State private var expandedSubCategoryIDs: Set<PersistentIdentifier?> = []
    
    init(initialCategory: Category? = nil) {
        _selectedCategory = State(initialValue: initialCategory)
    }
    
    // MARK: - Computed Properties
    
    private var activeCategory: Category? {
        selectedCategory ?? categories.first
    }
    
    private var categoryAssets: [Asset] {
        guard let cat = activeCategory else { return [] }
        return allAssets.filter { $0.category?.persistentModelID == cat.persistentModelID && !PortfolioMetrics.isSoldOff($0) }
    }
    
    private var categoryExchangeRate: Double {
        guard let cat = activeCategory else { return 1.0 }
        return PortfolioMetrics.currentInrExchangeRate(for: cat, currencies: currencies)
    }
    
    private var categoryTotalValueInINR: Double {
        let rate = categoryExchangeRate
        var total = 0.0
        for asset in categoryAssets {
            total += PortfolioMetrics.currentValueInINR(for: asset, rate: rate)
        }
        return total
    }
    
    struct SubCategoryAllocationGroup: Identifiable {
        let id: PersistentIdentifier? // nil for unassigned
        let subCategory: SubCategory?
        let name: String
        let assets: [Asset]
        let currentValueInINR: Double
        let actualPercent: Double
        let targetPercent: Double
        let driftPercent: Double
        let driftAmountINR: Double
    }
    
    struct AssetAllocationItem: Identifiable {
        var id: PersistentIdentifier { asset.persistentModelID }
        let asset: Asset
        let currentValueInINR: Double
        let actualCategoryPercent: Double
        let actualSubCategoryPercent: Double
        let targetPercent: Double
        let driftPercent: Double
        let driftAmountINR: Double
    }
    
    private var subCategoryGroups: [SubCategoryAllocationGroup] {
        guard let cat = activeCategory else { return [] }
        let assets = categoryAssets
        let rate = categoryExchangeRate
        var valueByAssetID: [PersistentIdentifier: Double] = [:]
        var totalCatVal = 0.0
        for asset in assets {
            let val = PortfolioMetrics.currentValueInINR(for: asset, rate: rate)
            valueByAssetID[asset.persistentModelID] = val
            totalCatVal += val
        }

        let assetsBySubCatID = Dictionary(grouping: assets, by: { $0.subCategory?.persistentModelID })
        var groups: [SubCategoryAllocationGroup] = []

        // Dynamic subcategories associated with this category
        let sortedSubs = cat.subCategories.sorted(by: { $0.name.localizedCompare($1.name) == .orderedAscending })

        for subCat in sortedSubs {
            let assetsInSub = assetsBySubCatID[subCat.persistentModelID] ?? []
            let subValINR = assetsInSub.reduce(0.0) { $0 + (valueByAssetID[$1.persistentModelID] ?? 0.0) }

            let actualPct = totalCatVal > 0 ? (subValINR / totalCatVal) * 100.0 : 0.0
            let targetPct = subCat.targetAllocationPercent
            let driftPct = actualPct - targetPct
            let targetValINR = totalCatVal * (targetPct / 100.0)
            let driftAmtINR = subValINR - targetValINR

            groups.append(SubCategoryAllocationGroup(
                id: subCat.persistentModelID,
                subCategory: subCat,
                name: subCat.name,
                assets: assetsInSub,
                currentValueInINR: subValINR,
                actualPercent: actualPct,
                targetPercent: targetPct,
                driftPercent: driftPct,
                driftAmountINR: driftAmtINR
            ))
        }

        // Unassigned assets
        let unassigned = assetsBySubCatID[nil] ?? []
        if !unassigned.isEmpty {
            let unassignedValINR = unassigned.reduce(0.0) { $0 + (valueByAssetID[$1.persistentModelID] ?? 0.0) }
            let actualPct = totalCatVal > 0 ? (unassignedValINR / totalCatVal) * 100.0 : 0.0
            let targetPct = 0.0
            let driftPct = actualPct - targetPct
            let driftAmtINR = unassignedValINR
            
            groups.append(SubCategoryAllocationGroup(
                id: nil,
                subCategory: nil,
                name: "Unassigned",
                assets: unassigned,
                currentValueInINR: unassignedValINR,
                actualPercent: actualPct,
                targetPercent: targetPct,
                driftPercent: driftPct,
                driftAmountINR: driftAmtINR
            ))
        }
        
        return groups
    }
    
    private var totalSubCategoryTargetSum: Double {
        guard let cat = activeCategory else { return 0.0 }
        return cat.subCategories.reduce(0.0) { $0 + $1.targetAllocationPercent }
    }
    
    private var isSubCategoryTargetValid: Bool {
        guard let cat = activeCategory, !cat.subCategories.isEmpty else { return true }
        return abs(totalSubCategoryTargetSum - 100.0) < 0.01
    }
    
    private func driftColor(_ drift: Double) -> Color {
        let absDrift = abs(drift)
        if absDrift <= 1.5 {
            return AppTheme.profit
        } else if absDrift <= 5.0 {
            return AppTheme.warning
        } else {
            return AppTheme.loss
        }
    }
    
    // MARK: - Body
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Category Picker Ribbon
                if categories.count > 1 {
                    categoryPickerRibbon
                }
                
                ScrollView {
                    VStack(spacing: 20) {
                        if let cat = activeCategory {
                            // Category Summary Header Card
                            categorySummaryCard(cat)
                            
                            // Subcategory Target Sum Warning if configured incorrectly
                            if !cat.subCategories.isEmpty && !isSubCategoryTargetValid {
                                targetWarningBanner
                            }
                            
                            // Subcategory Breakdown & Drift List
                            subcategoryBreakdownSection
                        } else {
                            ContentUnavailableView("No Category Selected", systemImage: "folder.badge.questionmark")
                        }
                    }
                    .padding(.vertical)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Asset Allocation & Drift")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    HStack(spacing: 12) {
                        Button {
                            showManageSubCategoriesSheet = true
                        } label: {
                            Image(systemName: "folder.badge.plus")
                        }
                        .disabled(activeCategory == nil)
                        
                        Button {
                            showEditTargetsSheet = true
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                        }
                        .disabled(activeCategory == nil)
                    }
                }
            }
            .onAppear {
                if selectedCategory == nil, let first = categories.first {
                    selectedCategory = first
                }
            }
            .sheet(isPresented: $showEditTargetsSheet) {
                if let cat = activeCategory {
                    SubCategoryTargetConfigSheet(category: cat)
                }
            }
            .sheet(isPresented: $showManageSubCategoriesSheet) {
                if let cat = activeCategory {
                    ManageSubCategoriesView(category: cat)
                }
            }
        }
    }
    
    // MARK: - Subviews
    
    private var categoryPickerRibbon: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(categories) { cat in
                    let isSelected = activeCategory?.persistentModelID == cat.persistentModelID
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            selectedCategory = cat
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: isSelected ? "folder.fill" : "folder")
                                .font(.subheadline)
                            Text(cat.name)
                                .font(.subheadline)
                                .fontWeight(isSelected ? .bold : .medium)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(isSelected ? AppTheme.accent : Color(.secondarySystemGroupedBackground))
                        .foregroundStyle(isSelected ? .white : .primary)
                        .clipShape(Capsule())
                        .shadow(color: isSelected ? AppTheme.accent.opacity(0.3) : Color.clear, radius: 4, y: 2)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
        }
        .background(Color(.systemBackground))
        .dividerBorderBottom()
    }
    
    private func categorySummaryCard(_ cat: Category) -> some View {
        VStack(spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(cat.name.uppercased())
                        .font(.caption2)
                        .fontWeight(.black)
                        .foregroundStyle(AppTheme.accent)
                        .tracking(1.0)
                    
                    Text("₹\(categoryTotalValueInINR.formattedComma)")
                        .font(.title2)
                        .fontWeight(.bold)
                    
                    if cat.currencyCode != "INR" {
                        Text("Category Currency: \(cat.currencyCode) (Rate: ₹\(categoryExchangeRate.formatted2))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                
                Spacer()
                
                VStack(alignment: .trailing, spacing: 4) {
                    HStack(spacing: 4) {
                        Image(systemName: "number")
                        Text("\(categoryAssets.count) Assets")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    
                    HStack(spacing: 4) {
                        Image(systemName: "square.grid.2x2")
                        Text("\(cat.subCategories.count) Subcategories")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                }
            }
            
            Divider()
            
            HStack(spacing: 12) {
                Button {
                    showEditTargetsSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "slider.horizontal.3")
                        Text("Set Targets")
                    }
                    .font(.caption.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(AppTheme.accent.opacity(0.12))
                    .foregroundStyle(AppTheme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                
                Button {
                    showManageSubCategoriesSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "folder.badge.plus")
                        Text("Manage Subcategories")
                    }
                    .font(.caption.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Color(.systemGray5))
                    .foregroundStyle(.primary)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .padding(.horizontal)
    }
    
    private var targetWarningBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(AppTheme.warning)
                .font(.title3)
            
            VStack(alignment: .leading, spacing: 2) {
                Text("Target Sum is \(String(format: "%.0f%%", totalSubCategoryTargetSum))")
                    .font(.subheadline.weight(.bold))
                Text("Subcategory target allocations must sum up to 100% for accurate drift analysis.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(12)
        .background(AppTheme.warning.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal)
    }
    
    private var subcategoryBreakdownSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("SUBCATEGORY & ASSET ALLOCATION")
                .font(.caption2)
                .fontWeight(.bold)
                .foregroundStyle(.secondary)
                .padding(.horizontal)
            
            if subCategoryGroups.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "chart.pie")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("No Active Assets Found")
                        .font(.headline)
                    Text("Add assets to '\(activeCategory?.name ?? "this category")' to view subcategory allocations.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(32)
                .frame(maxWidth: .infinity)
                .background(Color(.systemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .padding(.horizontal)
            } else {
                VStack(spacing: 16) {
                    ForEach(subCategoryGroups) { group in
                        subCategoryCard(group)
                    }
                }
                .padding(.horizontal)
            }
        }
    }
    
    private func subCategoryCard(_ group: SubCategoryAllocationGroup) -> some View {
        let isExpanded = expandedSubCategoryIDs.contains(group.id)
        
        return VStack(spacing: 0) {
            // Main Subcategory Header Bar
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                            if isExpanded {
                                expandedSubCategoryIDs.remove(group.id)
                            } else {
                                expandedSubCategoryIDs.insert(group.id)
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: isExpanded ? "chevron.down.circle.fill" : "chevron.right.circle.fill")
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.accent)
                            
                            Text(group.name)
                                .font(.headline)
                                .fontWeight(.bold)
                                .foregroundStyle(.primary)
                            
                            Text("(\(group.assets.count))")
                                .font(.caption)
                                .fontWeight(.semibold)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    
                    Spacer()
                    
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("₹\(group.currentValueInINR.formattedComma)")
                            .font(.subheadline)
                            .fontWeight(.bold)
                        
                        HStack(spacing: 4) {
                            Text(String(format: "%.1f%% Act vs %.0f%% Tgt", group.actualPercent, group.targetPercent))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                
                // Drift Metrics & Visual Bar
                HStack {
                    // Visual Allocation Track
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.gray.opacity(0.12))
                                .frame(height: 8)
                            
                            if group.targetPercent > 0 {
                                Rectangle()
                                    .fill(Color.secondary)
                                    .frame(width: 2, height: 16)
                                    .offset(x: min(geo.size.width - 2, geo.size.width * CGFloat(group.targetPercent / 100.0)))
                            }
                            
                            RoundedRectangle(cornerRadius: 4)
                                .fill(driftColor(group.driftPercent))
                                .frame(width: geo.size.width * CGFloat(max(0.005, min(100.0, group.actualPercent)) / 100.0), height: 8)
                        }
                    }
                    .frame(height: 16)
                    
                    // Drift Pill Badge
                    Text(String(format: "%@%.1f%% Drift", group.driftPercent >= 0 ? "+" : "", group.driftPercent))
                        .font(.caption2)
                        .fontWeight(.black)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(driftColor(group.driftPercent).opacity(0.12))
                        .foregroundStyle(driftColor(group.driftPercent))
                        .clipShape(Capsule())
                }
            }
            .padding(14)
            .background(Color(.systemBackground))
            
            // Expanded Individual Assets List
            if isExpanded {
                Divider()
                
                VStack(spacing: 0) {
                    let totalCatVal = categoryTotalValueInINR
                    let rate = categoryExchangeRate
                    
                    ForEach(0..<group.assets.count, id: \.self) { idx in
                        let asset = group.assets[idx]
                        let assetValINR = PortfolioMetrics.currentValueInINR(for: asset, rate: rate)
                        let assetCatPct = totalCatVal > 0 ? (assetValINR / totalCatVal) * 100.0 : 0.0
                        let assetSubPct = group.currentValueInINR > 0 ? (assetValINR / group.currentValueInINR) * 100.0 : 0.0
                        let assetTgtPct = asset.targetAllocationPercent
                        let assetDriftPct = assetCatPct - assetTgtPct
                        let assetTgtINR = totalCatVal * (assetTgtPct / 100.0)
                        let assetDriftAmt = assetValINR - assetTgtINR
                        
                        if idx > 0 {
                            Divider()
                                .padding(.leading, 32)
                        }
                        
                        HStack(spacing: 12) {
                            Image(systemName: "chart.bar.fill")
                                .font(.caption)
                                .foregroundStyle(AppTheme.accent)
                                .frame(width: 24)
                            
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(asset.name)
                                        .font(.subheadline)
                                        .fontWeight(.semibold)
                                    
                                    if !asset.ticker.isEmpty {
                                        Text(asset.ticker)
                                            .font(.caption2)
                                            .fontWeight(.bold)
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 2)
                                            .background(Color(.systemGray5))
                                            .clipShape(RoundedRectangle(cornerRadius: 4))
                                    }
                                }
                                
                                HStack(spacing: 6) {
                                    Text("Units: \(PortfolioMetrics.totalUnits(for: asset).formatted2)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text("·")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text("Share of Category: \(assetCatPct.formatted1)%")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            
                            Spacer()
                            
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("₹\(assetValINR.formattedComma)")
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                
                                if assetTgtPct > 0 {
                                    Text(String(format: "Tgt: %.1f%% (%@%.1f%%)", assetTgtPct, assetDriftPct >= 0 ? "+" : "", assetDriftPct))
                                        .font(.caption2)
                                        .fontWeight(.medium)
                                        .foregroundStyle(driftColor(assetDriftPct))
                                } else {
                                    Text("Share of SubCat: \(assetSubPct.formatted1)%")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(.vertical, 10)
                        .padding(.horizontal, 14)
                        .background(Color(.secondarySystemGroupedBackground))
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color(.systemGray4).opacity(0.3), lineWidth: 1)
        )
    }
}

// MARK: - SubCategory & Asset Target Configurator Sheet

struct SubCategoryTargetConfigSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    
    let category: Category
    
    @State private var subCategoryTargets: [PersistentIdentifier: Double] = [:]
    @State private var assetTargets: [PersistentIdentifier: Double] = [:]
    @State private var configureAssets = false
    
    private var sortedSubCategories: [SubCategory] {
        category.subCategories.sorted(by: { $0.name.localizedCompare($1.name) == .orderedAscending })
    }
    
    private var subCategoryTotalSum: Double {
        subCategoryTargets.values.reduce(0.0, +)
    }
    
    private var isSubCategorySumValid: Bool {
        sortedSubCategories.isEmpty || abs(subCategoryTotalSum - 100.0) < 0.01
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(category.name)
                                .font(.headline)
                            Text("Category Target Allocation: \(String(format: "%.0f", category.targetAllocationPercent))%")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                } header: {
                    Text("Category Context")
                }
                
                if sortedSubCategories.isEmpty {
                    Section {
                        VStack(spacing: 12) {
                            Text("No subcategories defined for \(category.name).")
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            Text("Create subcategories (e.g. Large Cap, Mid Cap, Banking, IT) to configure target allocations.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.vertical, 8)
                    }
                } else {
                    Section {
                        ForEach(sortedSubCategories) { subCat in
                            let id = subCat.persistentModelID
                            let currentTarget = subCategoryTargets[id] ?? 0.0
                            
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(subCat.name)
                                        .font(.subheadline)
                                        .fontWeight(.bold)
                                    Spacer()
                                    Text(String(format: "%.0f%%", currentTarget))
                                        .font(.subheadline)
                                        .fontWeight(.bold)
                                        .foregroundStyle(AppTheme.accent)
                                }
                                
                                Slider(
                                    value: Binding(
                                        get: { currentTarget },
                                        set: { newValue in
                                            subCategoryTargets[id] = newValue.rounded()
                                        }
                                    ),
                                    in: 0...100,
                                    step: 1.0
                                )
                                .tint(AppTheme.accent)
                            }
                            .padding(.vertical, 4)
                        }
                    } header: {
                        Text("Subcategory Target Allocations (%)")
                    } footer: {
                        Text("Set the desired percentage allocation for each subcategory within \(category.name). Total must equal 100%.")
                    }
                    
                    Section {
                        HStack {
                            Text("Subcategories Target Sum")
                                .fontWeight(.semibold)
                            Spacer()
                            Text(String(format: "%.0f%%", subCategoryTotalSum))
                                .font(.title3)
                                .fontWeight(.black)
                                .foregroundStyle(isSubCategorySumValid ? AppTheme.profit : AppTheme.loss)
                        }
                        
                        if !isSubCategorySumValid {
                            HStack {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(AppTheme.warning)
                                Text("Subcategory targets must sum up to exactly 100%.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } header: {
                        Text("Subcategory Target Validation")
                    }
                }
                
                // Asset level target configuration toggle
                Section {
                    Toggle("Configure Individual Asset Targets", isOn: $configureAssets)
                        .tint(AppTheme.accent)
                } footer: {
                    Text("Optionally assign specific target percentage goals to individual assets in this category.")
                }
                
                if configureAssets {
                    let activeCategoryAssets = category.assets.filter { !PortfolioMetrics.isSoldOff($0) }
                    
                    Section("Asset-Level Target Allocations") {
                        if activeCategoryAssets.isEmpty {
                            Text("No active assets in this category.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(activeCategoryAssets) { asset in
                                let id = asset.persistentModelID
                                let currentTarget = assetTargets[id] ?? 0.0
                                
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(asset.name)
                                                .font(.subheadline)
                                                .fontWeight(.semibold)
                                            if let sub = asset.subCategory {
                                                Text(sub.name)
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer()
                                        Text(String(format: "%.1f%%", currentTarget))
                                            .font(.subheadline)
                                            .fontWeight(.bold)
                                            .foregroundStyle(AppTheme.accent)
                                    }
                                    
                                    Slider(
                                        value: Binding(
                                            get: { currentTarget },
                                            set: { newValue in
                                                assetTargets[id] = (newValue * 2.0).rounded() / 2.0 // 0.5% steps
                                            }
                                        ),
                                        in: 0...100,
                                        step: 0.5
                                    )
                                    .tint(AppTheme.accent)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Configure Targets (\(category.name))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                    }
                    .fontWeight(.bold)
                    .disabled(!isSubCategorySumValid)
                }
            }
            .onAppear {
                var initialSubTargets: [PersistentIdentifier: Double] = [:]
                for subCat in sortedSubCategories {
                    initialSubTargets[subCat.persistentModelID] = subCat.targetAllocationPercent
                }
                subCategoryTargets = initialSubTargets
                
                var initialAssetTargets: [PersistentIdentifier: Double] = [:]
                for asset in category.assets {
                    if asset.targetAllocationPercent > 0 {
                        configureAssets = true
                    }
                    initialAssetTargets[asset.persistentModelID] = asset.targetAllocationPercent
                }
                assetTargets = initialAssetTargets
            }
        }
    }
    
    private func save() {
        for subCat in sortedSubCategories {
            if let val = subCategoryTargets[subCat.persistentModelID] {
                subCat.targetAllocationPercent = val
            }
        }
        
        for asset in category.assets {
            if let val = assetTargets[asset.persistentModelID] {
                asset.targetAllocationPercent = val
            }
        }
        
        do {
            try modelContext.save()
        } catch {
            print("Failed to save subcategory targets: \(error)")
        }
        
        dismiss()
    }
}

// MARK: - Helper Modifier for Border

private struct DividerBorderBottomModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .overlay(
                Rectangle()
                    .fill(Color(.systemGray4).opacity(0.4))
                    .frame(height: 1),
                alignment: .bottom
            )
    }
}

extension View {
    fileprivate func dividerBorderBottom() -> some View {
        self.modifier(DividerBorderBottomModifier())
    }
}
