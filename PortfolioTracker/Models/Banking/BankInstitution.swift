//
//  BankInstitution.swift
//  PortfolioTracker
//

import Foundation
import SwiftData

@Model
final class BankInstitution {
    #Index<BankInstitution>([\.name])
    var id: UUID = UUID()
    var name: String = ""
    var shortCode: String = ""
    var defaultCompoundingFrequencyRaw: String = InterestFrequency.quarterly.rawValue
    var defaultDayCountConventionRaw: String = FDCalculationConvention.indianQuarterly.rawValue
    var notes: String? = nil
    var createdAt: Date = Date()
    
    @Relationship(deleteRule: .cascade, inverse: \BankAccount.institution)
    var accounts: [BankAccount] = []
    
    var defaultCompoundingFrequency: InterestFrequency {
        get { InterestFrequency(rawValue: defaultCompoundingFrequencyRaw) ?? .quarterly }
        set { defaultCompoundingFrequencyRaw = newValue.rawValue }
    }
    
    var defaultDayCountConvention: FDCalculationConvention {
        get { FDCalculationConvention(rawValue: defaultDayCountConventionRaw) ?? .indianQuarterly }
        set { defaultDayCountConventionRaw = newValue.rawValue }
    }
    
    init(
        id: UUID = UUID(),
        name: String,
        shortCode: String = "",
        defaultCompoundingFrequency: InterestFrequency = .quarterly,
        defaultDayCountConvention: FDCalculationConvention = .indianQuarterly,
        notes: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.shortCode = shortCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        self.defaultCompoundingFrequencyRaw = defaultCompoundingFrequency.rawValue
        self.defaultDayCountConventionRaw = defaultDayCountConvention.rawValue
        self.notes = notes
        self.createdAt = createdAt
    }
}
