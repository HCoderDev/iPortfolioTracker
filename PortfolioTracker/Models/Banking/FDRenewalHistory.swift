//
//  FDRenewalHistory.swift
//  PortfolioTracker
//

import Foundation
import SwiftData

@Model
final class FDRenewalHistory {
    var id: UUID = UUID()
    var sourceFD: FixedDeposit?
    var sourceFDId: UUID = UUID()
    var renewedFDId: UUID = UUID()
    var rootFDId: UUID = UUID()
    var renewalDate: Date = Date()
    var renewalTypeRaw: String = FDRenewalType.renewPrincipalOnly.rawValue
    var previousPrincipal: Decimal = Decimal.zero
    var interestEarned: Decimal = Decimal.zero
    var interestPaidOut: Decimal = Decimal.zero
    var tdsDeducted: Decimal = Decimal.zero
    var newPrincipal: Decimal = Decimal.zero
    var newInterestRate: Decimal = Decimal.zero
    var newTenureSummary: String = ""
    var notes: String? = nil
    var createdAt: Date = Date()
    
    var renewalType: FDRenewalType {
        get { FDRenewalType(rawValue: renewalTypeRaw) ?? .renewPrincipalOnly }
        set { renewalTypeRaw = newValue.rawValue }
    }
    
    init(
        id: UUID = UUID(),
        sourceFD: FixedDeposit? = nil,
        sourceFDId: UUID,
        renewedFDId: UUID,
        rootFDId: UUID,
        renewalDate: Date = Date(),
        renewalType: FDRenewalType,
        previousPrincipal: Decimal,
        interestEarned: Decimal,
        interestPaidOut: Decimal,
        tdsDeducted: Decimal = Decimal.zero,
        newPrincipal: Decimal,
        newInterestRate: Decimal,
        newTenureSummary: String,
        notes: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.sourceFD = sourceFD
        self.sourceFDId = sourceFDId
        self.renewedFDId = renewedFDId
        self.rootFDId = rootFDId
        self.renewalDate = renewalDate
        self.renewalTypeRaw = renewalType.rawValue
        self.previousPrincipal = previousPrincipal
        self.interestEarned = interestEarned
        self.interestPaidOut = interestPaidOut
        self.tdsDeducted = tdsDeducted
        self.newPrincipal = newPrincipal
        self.newInterestRate = newInterestRate
        self.newTenureSummary = newTenureSummary
        self.notes = notes
        self.createdAt = createdAt
    }
}
