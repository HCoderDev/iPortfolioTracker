//
//  ExpenseCategory.swift
//  PortfolioTracker
//

import Foundation
import SwiftData
import SwiftUI

@Model
final class ExpenseCategory {
    #Index<ExpenseCategory>([\.name])
    var id: UUID = UUID()
    var name: String = ""
    var iconName: String = "tag.fill"
    var colorHex: String = "0A84FF"
    var monthlyBudget: Decimal? = nil
    var isArchived: Bool = false
    var notes: String? = nil
    var createdAt: Date = Date()
    
    @Relationship(deleteRule: .nullify, inverse: \ExpenseEntry.expenseCategory)
    var expenses: [ExpenseEntry] = []
    
    var color: Color {
        Color(hex: colorHex)
    }
    
    init(
        id: UUID = UUID(),
        name: String,
        iconName: String = "tag.fill",
        colorHex: String = "0A84FF",
        monthlyBudget: Decimal? = nil,
        isArchived: Bool = false,
        notes: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.iconName = iconName
        self.colorHex = colorHex
        self.monthlyBudget = monthlyBudget
        self.isArchived = isArchived
        self.notes = notes
        self.createdAt = createdAt
    }
}
