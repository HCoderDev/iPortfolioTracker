//
//  SubCategory.swift
//  PortfolioTracker
//

import Foundation
import SwiftData

@Model
final class SubCategory {
    #Index<SubCategory>([\.name])
    var name: String
    var category: Category?
    var targetAllocationRaw: Double? = 0.0
    
    @Relationship(deleteRule: .nullify, inverse: \Asset.subCategory)
    var assets: [Asset] = []
    
    var targetAllocationPercent: Double {
        get { targetAllocationRaw ?? 0.0 }
        set { targetAllocationRaw = newValue }
    }
    
    init(name: String, category: Category? = nil, targetAllocation: Double? = 0.0) {
        self.name = name
        self.category = category
        self.targetAllocationRaw = targetAllocation
    }
}
