//
//  FDMaturityInstruction.swift
//  PortfolioTracker
//

import Foundation
import SwiftData

@Model
final class FDMaturityInstruction {
    #Index<FDMaturityInstruction>([\.idempotencyKey])
    var id: UUID = UUID()
    var fixedDeposit: FixedDeposit?
    var instructionTypeRaw: String = FDMaturityInstructionType.closeFD.rawValue
    var executionStatusRaw: String = FDMaturityExecutionStatus.pending.rawValue
    var executionDate: Date? = nil
    var principalAmount: Decimal = Decimal.zero
    var interestAmount: Decimal = Decimal.zero
    var tdsAmount: Decimal = Decimal.zero
    var totalMaturityAmount: Decimal = Decimal.zero
    var amountCreditedToBank: Decimal = Decimal.zero
    var amountReinvested: Decimal = Decimal.zero
    var targetNewFDId: UUID? = nil
    var isPremature: Bool = false
    var penaltyApplied: Decimal = Decimal.zero
    var idempotencyKey: String = ""
    var notes: String? = nil
    var createdAt: Date = Date()
    
    var instructionType: FDMaturityInstructionType {
        get { FDMaturityInstructionType(rawValue: instructionTypeRaw) ?? .closeFD }
        set { instructionTypeRaw = newValue.rawValue }
    }
    
    var executionStatus: FDMaturityExecutionStatus {
        get { FDMaturityExecutionStatus(rawValue: executionStatusRaw) ?? .pending }
        set { executionStatusRaw = newValue.rawValue }
    }
    
    init(
        id: UUID = UUID(),
        fixedDeposit: FixedDeposit? = nil,
        instructionType: FDMaturityInstructionType,
        executionStatus: FDMaturityExecutionStatus = .executed,
        executionDate: Date? = Date(),
        principalAmount: Decimal,
        interestAmount: Decimal,
        tdsAmount: Decimal = Decimal.zero,
        totalMaturityAmount: Decimal,
        amountCreditedToBank: Decimal,
        amountReinvested: Decimal,
        targetNewFDId: UUID? = nil,
        isPremature: Bool = false,
        penaltyApplied: Decimal = Decimal.zero,
        idempotencyKey: String,
        notes: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.fixedDeposit = fixedDeposit
        self.instructionTypeRaw = instructionType.rawValue
        self.executionStatusRaw = executionStatus.rawValue
        self.executionDate = executionDate
        self.principalAmount = principalAmount
        self.interestAmount = interestAmount
        self.tdsAmount = tdsAmount
        self.totalMaturityAmount = totalMaturityAmount
        self.amountCreditedToBank = amountCreditedToBank
        self.amountReinvested = amountReinvested
        self.targetNewFDId = targetNewFDId
        self.isPremature = isPremature
        self.penaltyApplied = penaltyApplied
        self.idempotencyKey = idempotencyKey
        self.notes = notes
        self.createdAt = createdAt
    }
}
