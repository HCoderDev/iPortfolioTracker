//
//  AppIdeasView.swift
//  PortfolioTracker
//
//  Separate note tracker for capturing app enhancement ideas, UI/UX tweaks,
//  and future feature backlog items without mixing with investment rationale notes.
//

import SwiftUI
import SwiftData

struct AppIdeasView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \AppIdeaNote.updatedAt, order: .reverse) private var ideas: [AppIdeaNote]

    @State private var searchText = ""
    @State private var selectedStatus: AppIdeaStatus? = nil
    @State private var selectedArea: String? = nil
    @State private var showAddSheet = false
    @State private var ideaToEdit: AppIdeaNote?
    @State private var ideaToDelete: AppIdeaNote?
    @State private var showCopiedToast = false

    private var availableAreas: [String] {
        let unique = Set(ideas.map(\.area).filter { !$0.isEmpty })
        return unique.sorted()
    }

    private var filteredIdeas: [AppIdeaNote] {
        ideas
            .filter { note in
                if let status = selectedStatus, note.status != status {
                    return false
                }
                if let area = selectedArea, note.area != area {
                    return false
                }
                if !searchText.isEmpty {
                    let q = searchText.lowercased()
                    let matchTitle = note.title.lowercased().contains(q)
                    let matchDetails = note.details.lowercased().contains(q)
                    let matchArea = note.area.lowercased().contains(q)
                    if !matchTitle && !matchDetails && !matchArea {
                        return false
                    }
                }
                return true
            }
            .sorted { a, b in
                if a.isPinned != b.isPinned { return a.isPinned }
                let aDone = a.status == .implemented
                let bDone = b.status == .implemented
                if aDone != bDone { return !aDone }
                if a.priority.sortRank != b.priority.sortRank {
                    return a.priority.sortRank < b.priority.sortRank
                }
                return a.updatedAt > b.updatedAt
            }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerCard
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)

            ScrollView {
                LazyVStack(spacing: 12) {
                    if filteredIdeas.isEmpty {
                        ContentUnavailableView(
                            ideas.isEmpty ? "No App Ideas Yet" : "No Matching Ideas",
                            systemImage: "lightbulb.fill",
                            description: Text(
                                ideas.isEmpty
                                    ? "Jot down new features, UI improvements, or bug ideas you want to build in PortfolioTracker so nothing gets forgotten."
                                    : "Try clearing your search or status filter."
                            )
                        )
                        .padding(.vertical, 44)
                    } else {
                        ForEach(filteredIdeas) { idea in
                            ideaCard(idea)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("App Ideas")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showAddSheet = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                }
            }
        }
        .overlay(alignment: .top) {
            if showCopiedToast {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(AppTheme.profit)
                    Text("Idea Copied to Clipboard!")
                        .font(.caption.weight(.bold))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial)
                .clipShape(Capsule())
                .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
                .padding(.top, 10)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .sheet(isPresented: $showAddSheet) {
            AppIdeaFormSheet(ideaToEdit: nil)
        }
        .sheet(item: $ideaToEdit) { idea in
            AppIdeaFormSheet(ideaToEdit: idea)
        }
        .confirmationDialog(
            "Delete Idea Note?",
            isPresented: Binding(
                get: { ideaToDelete != nil },
                set: { if !$0 { ideaToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let target = ideaToDelete {
                    modelContext.delete(target)
                    try? modelContext.save()
                    ideaToDelete = nil
                }
            }
            Button("Cancel", role: .cancel) {
                ideaToDelete = nil
            }
        } message: {
            Text(ideaToDelete.map { "Delete \"\($0.title)\"? This cannot be undone." } ?? "")
        }
    }

    // MARK: - Header & Filters

    private var headerCard: some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("APP BUILD BACKLOG")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.5)
                        .foregroundStyle(.indigo)
                    Text("Feature Ideas & Notes")
                        .font(.title3.weight(.bold))
                }
                Spacer()

                Button {
                    showAddSheet = true
                } label: {
                    Label("New Idea", systemImage: "plus.circle.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.indigo)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 10) {
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search ideas, details, or area...", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color(.tertiarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 10))

                if !availableAreas.isEmpty {
                    Menu {
                        Button {
                            selectedArea = nil
                        } label: {
                            Label("All Areas", systemImage: selectedArea == nil ? "checkmark" : "")
                        }
                        Divider()
                        ForEach(availableAreas, id: \.self) { area in
                            Button {
                                selectedArea = area
                            } label: {
                                Label(area, systemImage: selectedArea == area ? "checkmark" : "")
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "tag")
                            Text(selectedArea ?? "All Areas")
                                .font(.system(size: 12, weight: .semibold))
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.caption2)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color.indigo.opacity(0.12))
                        .foregroundStyle(.indigo)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    statusChip(title: "All", count: ideas.count, status: nil, color: AppTheme.accent)
                    ForEach(AppIdeaStatus.allCases) { st in
                        let cnt = ideas.filter { $0.status == st }.count
                        statusChip(title: st.rawValue, count: cnt, status: st, color: st.color)
                    }
                }
            }
        }
        .modifier(AppTheme.cardStyle())
    }

    private func statusChip(title: String, count: Int, status: AppIdeaStatus?, color: Color) -> some View {
        let isSelected = selectedStatus == status
        return Button {
            selectedStatus = status
        } label: {
            HStack(spacing: 5) {
                Text(title)
                Text("\(count)")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(isSelected ? Color.white.opacity(0.25) : color.opacity(0.15))
                    .clipShape(Capsule())
            }
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(isSelected ? color : Color(.tertiarySystemGroupedBackground))
            .foregroundStyle(isSelected ? .white : .primary)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Idea Card

    private func ideaCard(_ idea: AppIdeaNote) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        if idea.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.caption2)
                                .foregroundStyle(.indigo)
                        }

                        Label(idea.status.rawValue, systemImage: idea.status.icon)
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(idea.status.color.opacity(0.14))
                            .foregroundStyle(idea.status.color)
                            .clipShape(Capsule())

                        Text(idea.priority.rawValue)
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(idea.priority.color.opacity(0.14))
                            .foregroundStyle(idea.priority.color)
                            .clipShape(Capsule())

                        Text(idea.area)
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color(.tertiarySystemGroupedBackground))
                            .foregroundStyle(.secondary)
                            .clipShape(Capsule())
                    }

                    Text(idea.title)
                        .font(.system(size: 15, weight: .bold))
                        .strikethrough(idea.status == .implemented, color: .secondary)
                        .foregroundStyle(idea.status == .implemented ? .secondary : .primary)
                }

                Spacer()

                Menu {
                    Button {
                        ideaToEdit = idea
                    } label: {
                        Label("Edit Idea", systemImage: "pencil")
                    }

                    Button {
                        idea.isPinned.toggle()
                        idea.updatedAt = Date()
                        try? modelContext.save()
                    } label: {
                        Label(idea.isPinned ? "Unpin" : "Pin to Top", systemImage: idea.isPinned ? "pin.slash" : "pin")
                    }

                    Menu("Set Status") {
                        ForEach(AppIdeaStatus.allCases) { st in
                            Button {
                                idea.status = st
                                idea.updatedAt = Date()
                                try? modelContext.save()
                            } label: {
                                Label(st.rawValue, systemImage: idea.status == st ? "checkmark" : st.icon)
                            }
                        }
                    }

                    Button {
                        copyIdeaToClipboard(idea)
                    } label: {
                        Label("Copy Idea Text", systemImage: "doc.on.doc")
                    }

                    Divider()

                    Button(role: .destructive) {
                        ideaToDelete = idea
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(4)
                }
            }

            if !idea.details.isEmpty {
                Text(idea.details)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Text("Updated \(idea.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                if idea.status != .implemented {
                    Button {
                        idea.status = .implemented
                        idea.updatedAt = Date()
                        try? modelContext.save()
                    } label: {
                        Label("Mark Done", systemImage: "checkmark.circle")
                            .font(.caption2.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .tint(AppTheme.profit)
                    .controlSize(.mini)
                }
            }
        }
        .modifier(AppTheme.cardStyle())
        .contentShape(Rectangle())
        .onTapGesture {
            ideaToEdit = idea
        }
    }

    private func copyIdeaToClipboard(_ idea: AppIdeaNote) {
        var lines = ["[\(idea.area) · \(idea.priority.rawValue) · \(idea.status.rawValue)] \(idea.title)"]
        if !idea.details.isEmpty {
            lines.append(idea.details)
        }
        UIPasteboard.general.string = lines.joined(separator: "\n\n")
        withAnimation {
            showCopiedToast = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation {
                showCopiedToast = false
            }
        }
    }
}

// MARK: - Add / Edit App Idea Form Sheet

private struct AppIdeaFormSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let ideaToEdit: AppIdeaNote?

    @State private var title = ""
    @State private var details = ""
    @State private var area = "General"
    @State private var status: AppIdeaStatus = .idea
    @State private var priority: AppIdeaPriority = .medium
    @State private var isPinned = false
    @State private var showDeleteConfirm = false

    private let suggestedAreas = [
        "General", "Dashboard", "Banking & FDs", "Assets",
        "Transactions", "CMP Updater", "Import / Export", "UI / UX"
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("Idea Summary") {
                    TextField("What do you want to build or fix?", text: $title)
                    TextField(
                        "Details, user flow, edge cases, or prompt notes...",
                        text: $details,
                        axis: .vertical
                    )
                    .lineLimit(4...12)
                }

                Section("Module / Area") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(suggestedAreas, id: \.self) { tag in
                                let selected = area.caseInsensitiveCompare(tag) == .orderedSame
                                Button(tag) {
                                    area = tag
                                }
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(selected ? Color.indigo : Color(.tertiarySystemFill))
                                .foregroundStyle(selected ? .white : .primary)
                                .clipShape(Capsule())
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    TextField("Custom Area / Screen", text: $area)
                }

                Section("Priority & Progress") {
                    Picker("Priority", selection: $priority) {
                        ForEach(AppIdeaPriority.allCases) { p in
                            Text(p.rawValue).tag(p)
                        }
                    }
                    .pickerStyle(.segmented)

                    Picker("Status", selection: $status) {
                        ForEach(AppIdeaStatus.allCases) { st in
                            Label(st.rawValue, systemImage: st.icon).tag(st)
                        }
                    }

                    Toggle("Pin Idea to Top", isOn: $isPinned)
                        .tint(.indigo)
                }

                if ideaToEdit != nil {
                    Section {
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Label("Delete Idea Note", systemImage: "trash")
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .navigationTitle(ideaToEdit == nil ? "New App Idea" : "Edit App Idea")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                    }
                    .bold()
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                if let idea = ideaToEdit {
                    title = idea.title
                    details = idea.details
                    area = idea.area
                    status = idea.status
                    priority = idea.priority
                    isPinned = idea.isPinned
                }
            }
            .confirmationDialog("Delete Idea Note?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let idea = ideaToEdit {
                        modelContext.delete(idea)
                        try? modelContext.save()
                    }
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private func save() {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        let cleanDetails = details.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanArea = area.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedArea = cleanArea.isEmpty ? "General" : cleanArea

        if let idea = ideaToEdit {
            idea.title = cleanTitle
            idea.details = cleanDetails
            idea.area = resolvedArea
            idea.status = status
            idea.priority = priority
            idea.isPinned = isPinned
            idea.updatedAt = Date()
        } else {
            let newIdea = AppIdeaNote(
                title: cleanTitle,
                details: cleanDetails,
                area: resolvedArea,
                status: status,
                priority: priority,
                isPinned: isPinned
            )
            modelContext.insert(newIdea)
        }
        try? modelContext.save()
        dismiss()
    }
}

#Preview {
    NavigationStack {
        AppIdeasView()
    }
    .modelContainer(for: [AppIdeaNote.self], inMemory: true)
}
