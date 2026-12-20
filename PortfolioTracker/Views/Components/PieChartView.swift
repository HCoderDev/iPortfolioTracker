//
//  PieChartView.swift
//  PortfolioTracker
//

import SwiftUI

struct PieSlice: Identifiable, Hashable {
    let id = UUID()
    let label: String
    let value: Double
}

enum AllocationDisplayMode: String, CaseIterable, Identifiable {
    case chart = "Chart"
    case table = "Table"
    
    var id: String { rawValue }
    
    var iconName: String {
        switch self {
        case .chart: return "chart.pie.fill"
        case .table: return "tablecells"
        }
    }
}

struct PieChartView: View {
    let slices: [PieSlice]
    let size: CGFloat
    var onSelectSlice: ((PieSlice) -> Void)? = nil
    
    init(slices: [PieSlice], size: CGFloat = 120, onSelectSlice: ((PieSlice) -> Void)? = nil) {
        self.slices = slices.sorted(by: { $0.value > $1.value })
        self.size = size
        self.onSelectSlice = onSelectSlice
    }
    
    private var total: Double {
        slices.reduce(0) { $0 + $1.value }
    }
    
    var body: some View {
        if total > 0 {
            HStack(spacing: 20) {
                // Pie Chart
                ZStack {
                    ForEach(Array(sliceAngles.enumerated()), id: \.element.slice.id) { index, entry in
                        PieSliceShape(startAngle: entry.start, endAngle: entry.end)
                            .fill(AppTheme.chartColors[index % AppTheme.chartColors.count])
                            .contentShape(PieSliceShape(startAngle: entry.start, endAngle: entry.end))
                            .onTapGesture {
                                onSelectSlice?(entry.slice)
                            }
                    }
                }
                .frame(width: size, height: size)
                
                // Legend
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(slices.enumerated()), id: \.element.id) { index, slice in
                        let pct = (slice.value / total) * 100
                        let rowContent = HStack(spacing: 6) {
                            Circle()
                                .fill(AppTheme.chartColors[index % AppTheme.chartColors.count])
                                .frame(width: 10, height: 10)
                            
                            Text("\(slice.label) (\(String(format: "%.1f", pct))%)")
                                .font(.caption)
                                .foregroundStyle(onSelectSlice != nil ? .primary : .secondary)
                                .lineLimit(1)
                            
                            if onSelectSlice != nil {
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        
                        if let onSelectSlice {
                            Button {
                                onSelectSlice(slice)
                            } label: {
                                rowContent
                                    .padding(.vertical, 2)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        } else {
                            rowContent
                        }
                    }
                }
            }
        }
    }
    
    private var sliceAngles: [(slice: PieSlice, start: Angle, end: Angle)] {
        var angles: [(slice: PieSlice, start: Angle, end: Angle)] = []
        var currentAngle = Angle.degrees(-90)
        
        for slice in slices {
            let sweep = Angle.degrees((slice.value / total) * 360)
            angles.append((slice: slice, start: currentAngle, end: currentAngle + sweep))
            currentAngle += sweep
        }
        return angles
    }
}

/// Reusable allocation card with a built-in Chart / Table toggle and optional slice/row drilldown.
struct AllocationChartOrTableCard: View {
    let title: String
    var subtitle: String? = nil
    let slices: [PieSlice]
    var currencyCode: String = "INR"
    var hintText: String? = nil
    var pieSize: CGFloat = 120
    var onSelectSlice: ((PieSlice) -> Void)? = nil
    
    @State private var displayMode: AllocationDisplayMode = .chart
    
    private var sortedSlices: [PieSlice] {
        slices.filter { $0.value > 0 }.sorted { $0.value > $1.value }
    }
    
    private var totalValue: Double {
        sortedSlices.reduce(0.0) { $0 + $1.value }
    }
    
    var body: some View {
        let items = sortedSlices
        if !items.isEmpty && totalValue > 0 {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.headline)
                        if let subtitle {
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    
                    Spacer()
                    
                    Picker("Display Mode", selection: $displayMode) {
                        ForEach(AllocationDisplayMode.allCases) { mode in
                            Image(systemName: mode.iconName)
                                .accessibilityLabel(mode.rawValue)
                                .tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 92)
                }
                
                if let hintText {
                    Text(hintText)
                        .font(.caption2)
                        .foregroundStyle(AppTheme.accent)
                }
                
                Divider()
                
                if displayMode == .chart {
                    PieChartView(slices: items, size: pieSize, onSelectSlice: onSelectSlice)
                } else {
                    allocationTableView(items: items)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.systemGray6))
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
    }
    
    @ViewBuilder
    private func allocationTableView(items: [PieSlice]) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text("ITEM")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("VALUE")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 90, alignment: .trailing)
                Text("SHARE")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 58, alignment: .trailing)
            }
            .padding(.bottom, 2)
            
            ForEach(Array(items.enumerated()), id: \.element.id) { index, slice in
                let pct = totalValue > 0 ? (slice.value / totalValue) * 100.0 : 0.0
                let color = AppTheme.chartColors[index % AppTheme.chartColors.count]
                
                let rowBody = VStack(spacing: 4) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(color)
                            .frame(width: 8, height: 8)
                        Text(slice.label)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        
                        Spacer()
                        
                        Text(slice.value.formattedCurrencyCompact(currencyCode: currencyCode))
                            .font(.subheadline.monospacedDigit())
                            .fontWeight(.semibold)
                            .foregroundStyle(.primary)
                            .frame(width: 90, alignment: .trailing)
                        
                        HStack(spacing: 3) {
                            Text(String(format: "%.1f%%", pct))
                                .font(.caption.monospacedDigit().weight(.bold))
                                .foregroundStyle(color)
                            if onSelectSlice != nil {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 58, alignment: .trailing)
                    }
                    
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.secondary.opacity(0.12))
                            Capsule()
                                .fill(color)
                                .frame(width: max(4, geo.size.width * CGFloat(min(100, max(0, pct)) / 100.0)))
                        }
                    }
                    .frame(height: 4)
                }
                .padding(.vertical, 3)
                .contentShape(Rectangle())
                
                if let onSelectSlice {
                    Button {
                        onSelectSlice(slice)
                    } label: {
                        rowBody
                    }
                    .buttonStyle(.plain)
                } else {
                    rowBody
                }
                
                if index < items.count - 1 {
                    Divider().opacity(0.4)
                }
            }
            
            Divider()
            
            HStack {
                Text("Total")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(totalValue.formattedCurrencyCompact(currencyCode: currencyCode))
                    .font(.subheadline.monospacedDigit().weight(.bold))
                    .frame(width: 90, alignment: .trailing)
                Text("100.0%")
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 58, alignment: .trailing)
            }
        }
    }
}

struct PieSliceShape: Shape {
    let startAngle: Angle
    let endAngle: Angle
    
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        
        path.move(to: center)
        path.addArc(center: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: false)
        path.closeSubpath()
        
        return path
    }
}
