//
//  PassiveIncomePreferences.swift
//  PortfolioTracker
//

import Foundation

/// Persisted user preferences for which passive income types and banking interest categories
/// are included or ignored in the Passive Income Tracker and Consolidated Passive Income views.
enum PassiveIncomePreferences {
    enum Keys {
        static let includeDividends = "passiveIncludeDividends"
        static let includeInterest = "passiveIncludeInterest"
        static let includeEpfIncome = "passiveIncludeEpfIncome"
        static let includeBenefitsAndOther = "passiveIncludeBenefitsAndOther"
        static let includeBankSavingsInterest = "passiveIncludeBankSavingsInterest"
        static let includeBankPeriodicFdInterest = "passiveIncludeBankPeriodicFdInterest"
        static let includeBankMaturityFdInterest = "passiveIncludeBankMaturityFdInterest"
    }
    
    private static func boolValue(forKey key: String, default defaultValue: Bool = true) -> Bool {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: key) == nil {
            return defaultValue
        }
        return defaults.bool(forKey: key)
    }
    
    static var includeDividends: Bool {
        get { boolValue(forKey: Keys.includeDividends) }
        set { UserDefaults.standard.set(newValue, forKey: Keys.includeDividends) }
    }
    
    static var includeInterest: Bool {
        get { boolValue(forKey: Keys.includeInterest) }
        set { UserDefaults.standard.set(newValue, forKey: Keys.includeInterest) }
    }
    
    static var includeEpfIncome: Bool {
        get { boolValue(forKey: Keys.includeEpfIncome) }
        set { UserDefaults.standard.set(newValue, forKey: Keys.includeEpfIncome) }
    }
    
    static var includeBenefitsAndOther: Bool {
        get { boolValue(forKey: Keys.includeBenefitsAndOther) }
        set { UserDefaults.standard.set(newValue, forKey: Keys.includeBenefitsAndOther) }
    }
    
    static var includeBankSavingsInterest: Bool {
        get { boolValue(forKey: Keys.includeBankSavingsInterest) }
        set { UserDefaults.standard.set(newValue, forKey: Keys.includeBankSavingsInterest) }
    }
    
    static var includeBankPeriodicFdInterest: Bool {
        get { boolValue(forKey: Keys.includeBankPeriodicFdInterest) }
        set { UserDefaults.standard.set(newValue, forKey: Keys.includeBankPeriodicFdInterest) }
    }
    
    static var includeBankMaturityFdInterest: Bool {
        get { boolValue(forKey: Keys.includeBankMaturityFdInterest) }
        set { UserDefaults.standard.set(newValue, forKey: Keys.includeBankMaturityFdInterest) }
    }
    
    static func resetDefaults() {
        includeDividends = true
        includeInterest = true
        includeEpfIncome = true
        includeBenefitsAndOther = true
        includeBankSavingsInterest = true
        includeBankPeriodicFdInterest = true
        includeBankMaturityFdInterest = true
    }
    
    static var ignoredGlobalTypeLabels: [String] {
        var ignored: [String] = []
        if !includeDividends { ignored.append("Dividends") }
        if !includeInterest { ignored.append("Interest") }
        if !includeEpfIncome { ignored.append("EPF Payouts") }
        if !includeBenefitsAndOther { ignored.append("Coupons & Benefits") }
        if !includeBankSavingsInterest { ignored.append("Bank Savings Interest") }
        if !includeBankPeriodicFdInterest { ignored.append("Periodic FD Interest") }
        if !includeBankMaturityFdInterest { ignored.append("Maturity FD Interest") }
        return ignored
    }
    
    /// Checks whether an `AssetTransaction` is allowed by the global passive income type toggles.
    static func isTransactionTypeAllowed(_ tx: AssetTransaction) -> Bool {
        let raw = tx.rawType.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        
        if tx.asset?.holdingType == .epf {
            return includeEpfIncome
        }
        if let catName = tx.asset?.category?.name.lowercased(),
           (catName.contains("epf") || catName.contains("provident")) {
            return includeEpfIncome
        }
        
        if raw.contains("DIVIDEND") || tx.type == .dividend {
            return includeDividends
        }
        if raw.contains("INTEREST") {
            return includeInterest
        }
        if raw.contains("COUPON") || raw.contains("BONUS") || raw.contains("SURVIVAL") ||
            raw.contains("RENT") || raw.contains("ROYALTY") {
            return includeBenefitsAndOther
        }
        return includeBenefitsAndOther
    }
    
    /// Checks whether a Banking `PassiveIncomeEntry` is allowed by the persisted banking interest toggles.
    static func isBankIncomeEntryAllowed(_ entry: PassiveIncomeEntry) -> Bool {
        switch entry.incomeType {
        case .savingsInterest, .otherBankInterest:
            return includeBankSavingsInterest
        case .fdInterest, .monthlyFDInterest, .quarterlyFDInterest, .halfYearlyFDInterest:
            return includeBankPeriodicFdInterest
        case .maturityInterest:
            return includeBankMaturityFdInterest
        }
    }
}
