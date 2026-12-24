//
//  Category.swift
//  PortfolioTracker
//

import Foundation
import SwiftData

@Model
final class Category {
    #Index<Category>([\.name])
    var name: String
    var currencyCode: String
    var lastInrExchangeRate: Double?
    var convertToInr: Bool?
    var isIndividualEquity: Bool? = false
    var isBank: Bool? = false
    var targetAllocation: Double? = 0.0
    var ltcgThresholdMonths: Int? = 12
    var passiveTransactionTypesRaw: String? = nil
    
    // CMP Auto Update Configuration (optional for backward compatibility)
    var cmpAutoUpdateEnabledRaw: Bool? = false
    var cmpProviderNameRaw: String? = nil
    var cmpBaseUrlRaw: String? = nil
    var cmpHttpMethodRaw: String? = "GET"
    var cmpHeadersJsonRaw: String? = nil
    var cmpQueryParamsJsonRaw: String? = nil
    var cmpSymbolPlaceholderRaw: String? = "{symbol}"
    var cmpJsonPathRaw: String? = nil
    var cmpDateJsonPathRaw: String? = nil
    var cmpCurrencyJsonPathRaw: String? = nil
    var cmpDateFormatRaw: String? = nil
    var cmpTimeoutSecondsRaw: Int? = 15
    var cmpRetryCountRaw: Int? = 1
    
    var cmpConfig: CategoryCmpConfig {
        get {
            CategoryCmpConfig(
                isEnabled: cmpAutoUpdateEnabledRaw ?? false,
                providerName: cmpProviderNameRaw ?? "",
                baseURL: cmpBaseUrlRaw ?? "",
                httpMethod: cmpHttpMethodRaw ?? "GET",
                headersJSON: cmpHeadersJsonRaw ?? "{}",
                queryParamsJSON: cmpQueryParamsJsonRaw ?? "{}",
                symbolPlaceholder: cmpSymbolPlaceholderRaw ?? "{symbol}",
                cmpJsonPath: cmpJsonPathRaw ?? "",
                dateJsonPath: cmpDateJsonPathRaw ?? "",
                currencyJsonPath: cmpCurrencyJsonPathRaw ?? "",
                dateFormat: cmpDateFormatRaw ?? "",
                timeoutSeconds: cmpTimeoutSecondsRaw ?? 15,
                retryCount: cmpRetryCountRaw ?? 1
            )
        }
        set {
            cmpAutoUpdateEnabledRaw = newValue.isEnabled
            cmpProviderNameRaw = newValue.providerName
            cmpBaseUrlRaw = newValue.baseURL
            cmpHttpMethodRaw = newValue.httpMethod
            cmpHeadersJsonRaw = newValue.headersJSON
            cmpQueryParamsJsonRaw = newValue.queryParamsJSON
            cmpSymbolPlaceholderRaw = newValue.symbolPlaceholder
            cmpJsonPathRaw = newValue.cmpJsonPath
            cmpDateJsonPathRaw = newValue.dateJsonPath
            cmpCurrencyJsonPathRaw = newValue.currencyJsonPath
            cmpDateFormatRaw = newValue.dateFormat
            cmpTimeoutSecondsRaw = newValue.timeoutSeconds
            cmpRetryCountRaw = newValue.retryCount
        }
    }
    
    func allowedPassiveTransactionTypes(includeExistingTransactions: Bool = true) -> [(id: String, name: String, icon: String)] {
        var holdingTypes: Set<HoldingType> = Set(assets.map { $0.holdingType })
        if holdingTypes.isEmpty {
            let lowerName = name.lowercased()
            if lowerName.contains("epf") || lowerName.contains("provident") {
                holdingTypes.insert(.epf)
            } else if lowerName.contains("lic") || lowerName.contains("insurance") || lowerName.contains("policy") || lowerName.contains("annuity") {
                holdingTypes.insert(.insuranceAnnuity)
            } else if lowerName.contains("fd") || lowerName.contains("fixed deposit") || lowerName.contains("rd") {
                holdingTypes.insert(.fixedDeposit)
            } else if lowerName.contains("post office") || lowerName.contains("ppf") || lowerName.contains("nsc") {
                holdingTypes.insert(.postOffice)
            } else {
                holdingTypes.insert(.investment)
            }
        }
        
        var result: [(id: String, name: String, icon: String)] = []
        
        for hType in holdingTypes {
            let config = TransactionTypeRegistry.shared.config(for: hType)
            for txConfig in config.allowedTransactions {
                let raw = txConfig.rawType.uppercased()
                if raw == "BUY" || raw == "SELL" || raw == "DEPOSIT" || raw == "WITHDRAWAL" || raw == "CONTRIBUTION" ||
                   raw == "EMPLOYEE_CONTRIBUTION" || raw == "EMPLOYER_CONTRIBUTION" || raw == "MATURITY" || raw == "SURRENDER" || raw == "PREMIUM" {
                    continue
                }
                if txConfig.affectsProfit || raw.contains("DIVIDEND") || raw.contains("INTEREST") || raw.contains("BONUS") || raw.contains("SURVIVAL") || raw.contains("COUPON") || raw.contains("RENT") {
                    if !result.contains(where: { $0.id == raw }) {
                        result.append((id: raw, name: txConfig.displayName, icon: txConfig.iconName))
                    }
                }
            }
        }
        
        if includeExistingTransactions {
            let catTx = assets.flatMap { $0.transactions }
            for tx in catTx {
                let raw = tx.rawType.uppercased()
                if raw.contains("EMPLOYER") || raw.contains("EMPLOYEE") || raw.contains("BUY") || raw.contains("SELL") || raw.contains("CONTRIBUTION") || raw.contains("DEPOSIT") || raw.contains("MATURITY") || raw.contains("PREMIUM") {
                    continue
                }
                if (raw.contains("DIVIDEND") || raw.contains("INTEREST") || raw.contains("BONUS") || raw.contains("SURVIVAL") || raw.contains("COUPON") || raw.contains("RENT") || raw.contains("ROYALTY")) && !result.contains(where: { $0.id == raw }) {
                    result.append((id: raw, name: raw.capitalized, icon: "tag.fill"))
                }
            }
        }
        
        if result.isEmpty {
            result.append((id: "DIVIDEND", name: "Dividend Received", icon: "gift.fill"))
        }
        
        return result
    }
    
    private static let emptyPassiveTypesSentinel = "__NONE__"
    private static let knownDistinctPassiveTypeIds: Set<String> = [
        "DIVIDEND", "INTEREST", "INTEREST_PAYOUT", "SURVIVAL_BENEFIT", "BONUS", "COUPON", "RENT", "ROYALTY"
    ]
    
    var passiveTransactionTypes: Set<String> {
        get {
            guard let raw = passiveTransactionTypesRaw else {
                return Set(allowedPassiveTransactionTypes(includeExistingTransactions: false).map { $0.id })
            }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed == Self.emptyPassiveTypesSentinel {
                return []
            }
            let array = trimmed
                .components(separatedBy: "|||")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
                .filter { !$0.isEmpty }
            return Set(array)
        }
        set {
            let cleaned = newValue
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
                .filter { !$0.isEmpty }
            passiveTransactionTypesRaw = cleaned.isEmpty
                ? Self.emptyPassiveTypesSentinel
                : cleaned.sorted().joined(separator: "|||")
        }
    }
    
    func isPassiveTransactionType(_ type: String) -> Bool {
        let clean = type.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if clean.contains("EMPLOYER") || clean.contains("EMPLOYEE") || clean.contains("CONTRIBUTION") ||
           clean == "BUY" || clean == "SELL" || clean == "DEPOSIT" || clean == "WITHDRAWAL" ||
           clean == "MATURITY" || clean == "SURRENDER" || clean == "PREMIUM" {
            return false
        }
        if passiveTransactionTypesRaw == nil {
            return Self.knownDistinctPassiveTypeIds.contains(clean) ||
                clean.contains("DIVIDEND") || clean.contains("INTEREST") || clean.contains("BONUS") ||
                clean.contains("SURVIVAL") || clean.contains("COUPON") || clean.contains("RENT") || clean.contains("ROYALTY")
        }
        let activeTypes = passiveTransactionTypes
        if activeTypes.isEmpty { return false }
        if activeTypes.contains(clean) { return true }
        if Self.knownDistinctPassiveTypeIds.contains(clean) { return false }
        return activeTypes.contains(where: { clean.contains($0) })
    }
    
    var isBankCategory: Bool {
        get { isBank ?? false }
        set {
            isBank = newValue
            if newValue {
                isIndividualEquity = false
            }
        }
    }
    
    var isEquityCategory: Bool {
        get { (isIndividualEquity ?? false) && !(isBank ?? false) }
        set {
            isIndividualEquity = newValue
            if newValue {
                isBank = false
            }
        }
    }
    
    var targetAllocationPercent: Double {
        get { targetAllocation ?? 0.0 }
        set { targetAllocation = newValue }
    }
    
    var isConvertToInr: Bool {
        get { convertToInr ?? true }
        set { convertToInr = newValue }
    }
    
    var ltcgMonths: Int {
        get {
            if let custom = ltcgThresholdMonths, custom > 0 {
                return custom
            }
            if currencyCode == "USD" || name.localizedCaseInsensitiveContains("US") || name.localizedCaseInsensitiveContains("Foreign") {
                return 24
            }
            return 12
        }
        set {
            ltcgThresholdMonths = newValue
        }
    }
    
    @Relationship(deleteRule: .cascade, inverse: \Asset.category)
    var assets: [Asset] = []
    
    @Relationship(deleteRule: .cascade, inverse: \SubCategory.category)
    var subCategories: [SubCategory] = []
    
    @Relationship(deleteRule: .nullify, inverse: \BankAccount.category)
    var bankAccounts: [BankAccount] = []
    
    init(
        name: String,
        currencyCode: String,
        lastInrExchangeRate: Double? = nil,
        convertToInr: Bool? = true,
        isIndividualEquity: Bool? = false,
        isBank: Bool? = false,
        targetAllocation: Double? = 0.0,
        ltcgThresholdMonths: Int? = 12
    ) {
        self.name = name
        self.currencyCode = currencyCode
        self.lastInrExchangeRate = lastInrExchangeRate
        self.convertToInr = convertToInr
        let resolvedIsBank = isBank ?? false
        self.isBank = resolvedIsBank
        self.isIndividualEquity = resolvedIsBank ? false : (isIndividualEquity ?? false)
        self.targetAllocation = targetAllocation
        self.ltcgThresholdMonths = ltcgThresholdMonths
    }
}
