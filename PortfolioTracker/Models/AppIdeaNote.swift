//
//  AppIdeaNote.swift
//  PortfolioTracker
//
//  Dedicated note tracker for app feature ideas, improvements, and backlog items,
//  stored separately from asset investment rationale notes.
//

import Foundation
import SwiftData
import SwiftUI

enum AppIdeaStatus: String, CaseIterable, Identifiable, Codable {
    case idea = "Idea"
    case planned = "Planned"
    case inProgress = "In Progress"
    case implemented = "Implemented"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .idea: return "lightbulb.fill"
        case .planned: return "calendar.badge.plus"
        case .inProgress: return "hammer.fill"
        case .implemented: return "checkmark.seal.fill"
        }
    }

    var color: Color {
        switch self {
        case .idea: return .indigo
        case .planned: return AppTheme.warning
        case .inProgress: return AppTheme.accent
        case .implemented: return AppTheme.profit
        }
    }
}

enum AppIdeaPriority: String, CaseIterable, Identifiable, Codable {
    case high = "High"
    case medium = "Medium"
    case low = "Low"

    var id: String { rawValue }

    var sortRank: Int {
        switch self {
        case .high: return 0
        case .medium: return 1
        case .low: return 2
        }
    }

    var color: Color {
        switch self {
        case .high: return AppTheme.loss
        case .medium: return AppTheme.warning
        case .low: return .secondary
        }
    }
}

@Model
final class AppIdeaNote {
    #Index<AppIdeaNote>([\.updatedAt], [\.statusRaw])
    var id: UUID = UUID()
    var title: String = ""
    var details: String = ""
    var area: String = "General"
    var statusRaw: String = AppIdeaStatus.idea.rawValue
    var priorityRaw: String = AppIdeaPriority.medium.rawValue
    var isPinned: Bool = false
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var implementedAt: Date? = nil

    var status: AppIdeaStatus {
        get { AppIdeaStatus(rawValue: statusRaw) ?? .idea }
        set {
            statusRaw = newValue.rawValue
            if newValue == .implemented {
                implementedAt = implementedAt ?? Date()
            } else {
                implementedAt = nil
            }
        }
    }

    var priority: AppIdeaPriority {
        get { AppIdeaPriority(rawValue: priorityRaw) ?? .medium }
        set { priorityRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        title: String,
        details: String = "",
        area: String = "General",
        status: AppIdeaStatus = .idea,
        priority: AppIdeaPriority = .medium,
        isPinned: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        implementedAt: Date? = nil
    ) {
        self.id = id
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.details = details.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanArea = area.trimmingCharacters(in: .whitespacesAndNewlines)
        self.area = cleanArea.isEmpty ? "General" : cleanArea
        self.statusRaw = status.rawValue
        self.priorityRaw = priority.rawValue
        self.isPinned = isPinned
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.implementedAt = status == .implemented ? (implementedAt ?? updatedAt) : nil
    }
}
