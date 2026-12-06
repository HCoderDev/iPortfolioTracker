//
//  FDMaturityCalendarView.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData

struct FDMaturityCalendarView: View {
    let accounts: [BankAccount]
    let fixedDeposits: [FixedDeposit]
    
    @AppStorage("fdAlertWindowDays") private var fdAlertWindowDays: Int = 30
    @State private var selectedBank = "All Banks"
    @State private var selectedAccountId: UUID? = nil
    @State private var selectedMonthKey = "All Months"
    @State private var selectedStatusFilter: String = "Open Only"
    @State private var minRateStr = ""
    @State private var minPrincipalStr = ""
    @State private var showNotificationSettings = false
    @State private var selectedFDForAction: FixedDeposit?
    
    private var bankNames: [String] {
        ["All Banks"] + Set(fixedDeposits.compactMap { $0.bankAccount?.bankName }).sorted()
    }
    
    private var maturityMonths: [String] {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM yyyy"
        let keys = Set(fixedDeposits.map { formatter.string(from: $0.maturityDate) })
        return ["All Months"] + keys.sorted()
    }
    
    private var filteredFDs: [FixedDeposit] {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM yyyy"
        let minRate = Decimal(string: minRateStr) ?? 0
        let minPrincipal = Decimal(string: minPrincipalStr) ?? 0
        
        return fixedDeposits.filter { fd in
            if selectedBank != "All Banks" && fd.bankAccount?.bankName != selectedBank { return false }
            if let accId = selectedAccountId, fd.bankAccount?.id != accId { return false }
            if selectedMonthKey != "All Months" && formatter.string(from: fd.maturityDate) != selectedMonthKey { return false }
            if selectedStatusFilter == "Open Only" && !fd.status.isOpen { return false }
            if selectedStatusFilter == "Closed Only" && fd.status.isOpen { return false }
            if fd.interestRate < minRate { return false }
            if fd.principalAmount < minPrincipal { return false }
            return true
        }.sorted { $0.maturityDate < $1.maturityDate }
    }
    
    private var overdueOrAwaiting: [FixedDeposit] {
        filteredFDs.filter { $0.urgencyStatus() == .actionRequired }
    }
    
    private var nearMaturity7d: [FixedDeposit] {
        filteredFDs.filter { $0.urgencyStatus() == .nearMaturity }
    }
    
    private var upcoming30d: [FixedDeposit] {
        filteredFDs.filter { $0.urgencyStatus() == .upcoming }
    }
    
    private var next90d: [FixedDeposit] {
        filteredFDs.filter {
            guard $0.status.isOpen else { return false }
            let rem = $0.remainingDays()
            return rem > 30 && rem <= 90 && $0.urgencyStatus() != .actionRequired
        }
    }
    
    private var laterFDs: [FixedDeposit] {
        filteredFDs.filter {
            guard $0.status.isOpen else { return false }
            return $0.remainingDays() > 90 && $0.urgencyStatus() != .actionRequired
        }
    }
    
    private var recentlyClosedFDs: [FixedDeposit] {
        filteredFDs.filter { !$0.status.isOpen }.sorted { ($0.closedAt ?? $0.maturityDate) > ($1.closedAt ?? $1.maturityDate) }
    }
    
    private var thisMonthFDs: [FixedDeposit] {
        let cal = Calendar.current
        let now = Date()
        return filteredFDs.filter {
            $0.status.isOpen &&
            cal.component(.year, from: $0.maturityDate) == cal.component(.year, from: now) &&
            cal.component(.month, from: $0.maturityDate) == cal.component(.month, from: now)
        }
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Notification & Summary Strip
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("FD MATURITY CALENDAR")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(AppTheme.accent)
                            Text("Alert window: \(fdAlertWindowDays) days · \(thisMonthFDs.count) maturing this month")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            showNotificationSettings = true
                        } label: {
                            Label("Alerts", systemImage: "bell.badge")
                                .font(.caption.weight(.bold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    
                    // Filters
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Picker("Bank", selection: $selectedBank) {
                                ForEach(bankNames, id: \.self) { Text($0).tag($0) }
                            }
                            .pickerStyle(.menu)
                            
                            Picker("Account", selection: $selectedAccountId) {
                                Text("All Accounts").tag(nil as UUID?)
                                ForEach(accounts) { acc in
                                    Text(acc.displayTitle).tag(acc.id as UUID?)
                                }
                            }
                            .pickerStyle(.menu)
                            
                            Picker("Month", selection: $selectedMonthKey) {
                                ForEach(maturityMonths, id: \.self) { Text($0).tag($0) }
                            }
                            .pickerStyle(.menu)
                            
                            Picker("Status", selection: $selectedStatusFilter) {
                                Text("Open Only").tag("Open Only")
                                Text("Closed Only").tag("Closed Only")
                                Text("All").tag("All")
                            }
                            .pickerStyle(.menu)
                        }
                    }
                    
                    HStack(spacing: 10) {
                        TextField("Min Rate %", text: $minRateStr)
                            .keyboardType(.decimalPad)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption)
                        TextField("Min Principal ₹", text: $minPrincipalStr)
                            .keyboardType(.decimalPad)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption)
                    }
                }
                .modifier(AppTheme.cardStyle())
                
                if filteredFDs.isEmpty {
                    ContentUnavailableView(
                        "No Maturities Match Filters",
                        systemImage: "calendar",
                        description: Text("Try clearing filters or create a Fixed Deposit.")
                    )
                    .padding(.top, 30)
                } else {
                    calendarBucket(title: "Action Required (Past Maturity / Awaiting)", items: overdueOrAwaiting, color: AppTheme.loss)
                    calendarBucket(title: "Near Maturity (0–7 Days)", items: nearMaturity7d, color: .orange)
                    calendarBucket(title: "Upcoming (8–30 Days)", items: upcoming30d, color: AppTheme.warning)
                    calendarBucket(title: "Next 31–90 Days", items: next90d, color: AppTheme.accent)
                    calendarBucket(title: "Beyond 90 Days", items: laterFDs, color: AppTheme.profit)
                    calendarBucket(title: "Recently Closed / Renewed", items: recentlyClosedFDs, color: .secondary)
                }
            }
            .padding(16)
        }
        .sheet(item: $selectedFDForAction) { fd in
            FDMaturityWorkflowSheet(fixedDeposit: fd)
        }
        .alert("Maturity Alert Threshold", isPresented: $showNotificationSettings) {
            Button("7 Days") { fdAlertWindowDays = 7 }
            Button("15 Days") { fdAlertWindowDays = 15 }
            Button("30 Days") { fdAlertWindowDays = 30 }
            Button("60 Days") { fdAlertWindowDays = 60 }
            Button("90 Days") { fdAlertWindowDays = 90 }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Choose how many days before FD maturity to highlight alerts in the Banking Dashboard.")
        }
    }
    
    @ViewBuilder
    private func calendarBucket(title: String, items: [FixedDeposit], color: Color) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Circle().fill(color).frame(width: 8, height: 8)
                    Text("\(title) (\(items.count))")
                        .font(.subheadline.weight(.bold))
                    Spacer()
                    let totalMat = items.reduce(Decimal.zero) { $0 + $1.effectiveExpectedMaturityAmount }
                    Text(totalMat.formattedINRCompact())
                        .font(.caption.weight(.bold))
                        .foregroundStyle(color)
                }
                
                Divider()
                
                ForEach(items) { fd in
                    HStack {
                        NavigationLink(destination: FixedDepositDetailView(fixedDeposit: fd)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(fd.displayName)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text("\(fd.bankAccount?.displayTitle ?? "Bank") · \(fd.maturityDate.formatted(date: .abbreviated, time: .omitted)) · \(fd.interestRate.doubleValue.formatted2)%")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        
                        Spacer()
                        
                        VStack(alignment: .trailing, spacing: 3) {
                            Text(fd.effectiveExpectedMaturityAmount.formattedINR())
                                .font(.caption.weight(.bold))
                                .monospacedDigit()
                            if fd.status.isOpen {
                                if fd.urgencyStatus() == .actionRequired || fd.remainingDays() <= 7 {
                                    Button("Act") {
                                        selectedFDForAction = fd
                                    }
                                    .font(.system(size: 10, weight: .bold))
                                    .buttonStyle(.borderedProminent)
                                    .tint(color)
                                    .controlSize(.mini)
                                } else {
                                    Text("\(fd.remainingDays())d left")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(color)
                                }
                            } else {
                                Text(fd.status.rawValue)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 3)
                    Divider()
                }
            }
            .modifier(AppTheme.cardStyle())
        }
    }
}
