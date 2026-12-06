//
//  CategoryListView.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData

struct CategoryListView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Category.name) private var categories: [Category]
    @Query private var currencies: [Currency]
    
    @State private var showAddSheet = false
    @State private var showTargetAllocationSheet = false
    @State private var showSubCategoryAllocationSheet = false
    @State private var categoryToEdit: Category?
    @State private var searchText = ""
    
    var filteredCategories: [Category] {
        if searchText.isEmpty {
            return categories
        } else {
            return categories.filter { $0.name.localizedCaseInsensitiveContains(searchText) || $0.currencyCode.localizedCaseInsensitiveContains(searchText) }
        }
    }
    
    var body: some View {
        List {
            if filteredCategories.isEmpty {
                if searchText.isEmpty {
                    ContentUnavailableView(
                        "No Categories",
                        systemImage: "folder",
                        description: Text("Add a category to organize your assets.")
                    )
                } else {
                    ContentUnavailableView.search(text: searchText)
                }
            } else {
                ForEach(filteredCategories) { category in
                    CategoryRow(category: category, onEdit: {
                        categoryToEdit = category
                    }, onDelete: {
                        deleteCategory(category)
                    })
                }
                .onDelete(perform: deleteCategories)
            }
        }
        .navigationTitle("Categories")
        .searchable(text: $searchText, prompt: "Search Categories")
        .navigationDestination(for: Category.self) { category in
            CategoryDetailView(category: category)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                HStack(spacing: 16) {
                    Button {
                        showSubCategoryAllocationSheet = true
                    } label: {
                        Image(systemName: "chart.pie.fill")
                    }
                    
                    Button {
                        showTargetAllocationSheet = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    
                    Button {
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                    .disabled(currencies.isEmpty)
                }
            }
        }
        .sheet(isPresented: $showAddSheet) {
            CategoryFormSheet(category: nil, currencies: currencies)
        }
        .sheet(isPresented: $showTargetAllocationSheet) {
            TargetAllocationConfigSheet()
        }
        .sheet(isPresented: $showSubCategoryAllocationSheet) {
            SubCategoryAllocationSheet()
        }
        .sheet(item: $categoryToEdit) { category in
            CategoryFormSheet(category: category, currencies: currencies)
        }
    }
    
    private func deleteCategories(offsets: IndexSet) {
        for index in offsets {
            modelContext.delete(filteredCategories[index])
        }
    }
    
    private func deleteCategory(_ category: Category) {
        modelContext.delete(category)
    }
}

// MARK: - Category Row

struct CategoryRow: View {
    let category: Category
    let onEdit: () -> Void
    let onDelete: () -> Void
    @State private var isHovered = false
    
    var body: some View {
        HStack(spacing: 12) {
            NavigationLink(value: category) {
                HStack(spacing: 14) {
                    Image(systemName: "folder.fill")
                        .font(.title2)
                        .foregroundStyle(AppTheme.accent)
                        .frame(width: 36, height: 36)
                        .background(AppTheme.accent.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(category.name)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.primary)
                            
                            if category.isBankCategory {
                                Text("BANK")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(AppTheme.profit)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(AppTheme.profit.opacity(0.12))
                                    .clipShape(Capsule())
                            } else if category.isIndividualEquity ?? false {
                                Text("EQUITY")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(AppTheme.accent)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(AppTheme.accent.opacity(0.12))
                                    .clipShape(Capsule())
                            }
                        }
                        
                        Text("Currency: \(category.currencyCode) · Target Alloc: \(category.targetAllocationPercent.formatted2)%")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        
                        if let updatedDate = category.lastUpdatedDate {
                            HStack(spacing: 4) {
                                Image(systemName: "clock.arrow.circlepath")
                                    .font(.system(size: 10))
                                Text("Data updated up to: \(updatedDate.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .foregroundStyle(AppTheme.accent)
                        }
                    }
                    
                    Spacer()
                }
            }
            .buttonStyle(.plain)
            
            HStack(spacing: 8) {
                Button {
                    onEdit()
                } label: {
                    Image(systemName: "pencil.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(AppTheme.accent)
                }
                .buttonStyle(.plain)
                
                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Image(systemName: "trash.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(AppTheme.loss)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 6)
    }
}



// MARK: - Category Form Sheet

struct CategoryFormSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    
    let category: Category?
    let currencies: [Currency]
    
    @State private var name: String = ""
    @State private var selectedCurrencyCode: String = ""
    @State private var isIndividualEquity: Bool = false
    @State private var isBank: Bool = false
    @State private var ltcgThresholdMonths: Int = 12
    @State private var selectedPassiveTypes: Set<String> = []
    @State private var hasUpdatedDate: Bool = false
    @State private var lastUpdatedDate: Date = Date()
    @State private var showCmpConfigSheet: Bool = false
    
    private var defaultCurrency: Currency? {
        currencies.first(where: { $0.isDefault }) ?? currencies.first
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Category Details") {
                    TextField("Category Name (e.g. Indian Stocks)", text: $name)
                    
                    Picker("Currency", selection: $selectedCurrencyCode) {
                        if currencies.isEmpty {
                            Text("No currencies available").tag("")
                        }
                        ForEach(currencies) { currency in
                            Text(currency.code).tag(currency.code)
                        }
                    }
                    
                    Toggle("Is Individual Equity Category", isOn: $isIndividualEquity)
                        .tint(AppTheme.accent)
                        .onChange(of: isIndividualEquity) { _, newValue in
                            if newValue { isBank = false }
                        }
                    
                    Toggle("Is Bank Category", isOn: $isBank)
                        .tint(AppTheme.profit)
                        .onChange(of: isBank) { _, newValue in
                            if newValue { isIndividualEquity = false }
                        }
                    
                    Text("Bank and Individual Equity flags are mutually exclusive. Bank categories let you add bank accounts with balances and FDs/RDs under each bank.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                
                Section("Tax & Capital Gains Threshold") {
                    Picker("LTCG Holding Duration", selection: $ltcgThresholdMonths) {
                        Text("1 Year (12 months) — e.g. Indian Equity / MF").tag(12)
                        Text("2 Years (24 months) — e.g. US Stocks / Unlisted").tag(24)
                        Text("3 Years (36 months) — e.g. Debt MFs / Gold").tag(36)
                        Text("6 Months (6 months)").tag(6)
                    }
                    
                    Text("Assets in this category held longer than \(ltcgThresholdMonths) months qualify for Long Term Capital Gains (LTCG). Assets held for \(ltcgThresholdMonths) months or less qualify as STCG.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                
                Section("Passive Income Rules for Category") {
                    Text("Select which transaction types qualify as Passive Income for assets in '\(name.isEmpty ? "this Category" : name)':")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    
                    let dummyCat = category ?? Category(name: name, currencyCode: selectedCurrencyCode)
                    let availableTypes = dummyCat.allowedPassiveTransactionTypes()
                    
                    ForEach(availableTypes, id: \.id) { item in
                        Toggle(isOn: Binding(
                            get: { selectedPassiveTypes.contains(item.id) },
                            set: { isSelected in
                                if isSelected {
                                    selectedPassiveTypes.insert(item.id)
                                } else {
                                    selectedPassiveTypes.remove(item.id)
                                }
                            }
                        )) {
                            HStack(spacing: 8) {
                                Image(systemName: item.icon)
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.accent)
                                Text(item.name)
                                    .font(.system(size: 13, weight: .medium))
                            }
                        }
                        .tint(AppTheme.accent)
                    }
                }
                
                Section("Data Freshness / Updated Up To") {
                    Toggle("Track Last Updated Date", isOn: $hasUpdatedDate)
                        .tint(AppTheme.accent)
                    
                    if hasUpdatedDate {
                        DatePicker(
                            "Data Updated Up To",
                            selection: $lastUpdatedDate,
                            displayedComponents: [.date, .hourAndMinute]
                        )
                        
                        Button {
                            lastUpdatedDate = Date()
                        } label: {
                            HStack {
                                Image(systemName: "clock.arrow.circlepath")
                                Text("Set to Current Date & Time Today")
                            }
                            .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.borderless)
                        .tint(AppTheme.accent)
                    }
                }
                
                if let cat = category {
                    Section("CMP Auto Update") {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("External Market Provider")
                                    .font(.subheadline)
                                Text(cat.cmpConfig.isEnabled ? (cat.cmpConfig.providerName.isEmpty ? "Enabled" : cat.cmpConfig.providerName) : "Not Configured")
                                    .font(.caption)
                                    .foregroundStyle(cat.cmpConfig.isEnabled ? AppTheme.gain : .secondary)
                            }
                            Spacer()
                            Button("Configure...") {
                                showCmpConfigSheet = true
                            }
                            .font(.caption.weight(.semibold))
                        }
                    }
                }
                
                if category != nil {
                    Section {
                        Button("Delete Category", role: .destructive) {
                            deleteCategory()
                        }
                    }
                }
            }
            .navigationTitle(category == nil ? "Add Category" : "Edit Category")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showCmpConfigSheet) {
                if let cat = category {
                    CategoryCmpConfigSheet(category: cat)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || selectedCurrencyCode.isEmpty)
                }
            }
            .onAppear {
                if let category = category {
                    name = category.name
                    selectedCurrencyCode = category.currencyCode
                    isBank = category.isBankCategory
                    isIndividualEquity = isBank ? false : (category.isIndividualEquity ?? false)
                    ltcgThresholdMonths = category.ltcgMonths
                    selectedPassiveTypes = category.passiveTransactionTypes
                    if let date = category.lastUpdatedDate {
                        hasUpdatedDate = true
                        lastUpdatedDate = date
                    } else {
                        hasUpdatedDate = false
                        lastUpdatedDate = Date()
                    }
                } else {
                    selectedCurrencyCode = defaultCurrency?.code ?? ""
                    isIndividualEquity = false
                    isBank = false
                    ltcgThresholdMonths = 12
                    selectedPassiveTypes = Set(Category(name: name, currencyCode: selectedCurrencyCode).allowedPassiveTransactionTypes().map { $0.id })
                    hasUpdatedDate = true
                    lastUpdatedDate = Date()
                }
            }
        }
    }
    
    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        guard !trimmedName.isEmpty, !selectedCurrencyCode.isEmpty else { return }
        
        let finalUpdatedDate = hasUpdatedDate ? lastUpdatedDate : nil
        
        let resolvedIsBank = isBank
        let resolvedIsEquity = resolvedIsBank ? false : isIndividualEquity
        
        if let category = category {
            category.name = trimmedName
            category.currencyCode = selectedCurrencyCode
            category.isBank = resolvedIsBank
            category.isIndividualEquity = resolvedIsEquity
            category.ltcgThresholdMonths = ltcgThresholdMonths
            category.passiveTransactionTypes = selectedPassiveTypes
            category.lastUpdatedDate = finalUpdatedDate
            if resolvedIsBank {
                _ = try? BankingService.ensureDefaultCashInHandAccount(for: category, in: modelContext)
            }
        } else {
            let newCategory = Category(
                name: trimmedName,
                currencyCode: selectedCurrencyCode,
                isIndividualEquity: resolvedIsEquity,
                isBank: resolvedIsBank,
                lastUpdatedDate: finalUpdatedDate,
                ltcgThresholdMonths: ltcgThresholdMonths
            )
            newCategory.passiveTransactionTypes = selectedPassiveTypes
            modelContext.insert(newCategory)
            if resolvedIsBank {
                _ = try? BankingService.ensureDefaultCashInHandAccount(for: newCategory, in: modelContext)
            }
        }
    }
    
    private func deleteCategory() {
        guard let category else { return }
        modelContext.delete(category)
        dismiss()
    }
}


