//
//  FITrackerDetailView.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData

struct FITrackerDetailView: View {
    @Query(sort: \Category.name) private var categories: [Category]
    @Query(sort: \Asset.name) private var assets: [Asset]
    @Query(sort: \Currency.code) private var currencies: [Currency]
    @Query(sort: \BankAccount.nickname) private var bankAccounts: [BankAccount]
    @Query(sort: \FixedDeposit.maturityDate) private var fixedDeposits: [FixedDeposit]
    @Query(sort: \CreditCard.cardName) private var creditCards: [CreditCard]
    
    private var totalNetworthInINR: Double {
        let assetTotal = assets.reduce(0.0) { sum, asset in
            guard let cat = asset.category else { return sum }
            let rate = PortfolioMetrics.currentInrExchangeRate(for: cat, currencies: currencies)
            return sum + PortfolioMetrics.currentValueInINR(for: asset, rate: rate)
        }
        let bankingTotal = BankingPortfolioIntegration.totalBankingAssetsINR(
            accounts: bankAccounts,
            fixedDeposits: fixedDeposits,
            creditCards: creditCards
        )
        return assetTotal + bankingTotal
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                FICalculationCard(currentNetWorth: totalNetworthInINR)
            }
            .padding(20)
        }
        .navigationTitle("Time to FI")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack {
        FITrackerDetailView()
    }
}
