import SwiftUI

/// 城市搜索（支持中文名）+ 当前定位 + 常用城市收藏。
struct CitySearchView: View {
    @ObservedObject var viewModel: WeatherViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var keyword = ""
    @State private var results: [Place] = []
    @State private var isSearching = false
    @State private var searchError: String?
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        dismiss()
                        Task { await viewModel.locate() }
                    } label: {
                        Label("使用当前定位", systemImage: "location.fill")
                    }
                    Button {
                        dismiss()
                        Task { await viewModel.select(.bazhou) }
                    } label: {
                        Label("默认地点：巴州区", systemImage: "house.fill")
                    }
                }

                if !viewModel.favorites.isEmpty {
                    Section("常用城市") {
                        ForEach(viewModel.favorites) { place in
                            placeRow(place)
                        }
                        .onDelete { viewModel.removeFavorites(at: $0) }
                    }
                }

                if isSearching {
                    HStack { ProgressView(); Text("搜索中…").foregroundStyle(.secondary) }
                } else if let searchError {
                    Text(searchError).foregroundStyle(.orange)
                } else if !results.isEmpty {
                    Section("搜索结果") {
                        ForEach(results) { place in
                            placeRow(place)
                        }
                    }
                } else if keyword.trimmingCharacters(in: .whitespaces).count >= 2 {
                    Text("没有找到这个城市，换个写法试试（如「巴中」「成都」）。")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("选择城市")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $keyword, prompt: "搜索城市，如：巴中、成都、北京")
            .onChange(of: keyword) { _, newValue in
                scheduleSearch(newValue)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }

    private func placeRow(_ place: Place) -> some View {
        HStack {
            Button {
                dismiss()
                Task { await viewModel.select(place) }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name).foregroundStyle(.primary)
                    if let detail = place.detail, !detail.isEmpty {
                        Text(detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
            Button {
                viewModel.toggleFavorite(place)
            } label: {
                Image(systemName: viewModel.isFavorite(place) ? "star.fill" : "star")
                    .foregroundStyle(viewModel.isFavorite(place) ? .yellow : .secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(viewModel.isFavorite(place) ? "取消收藏" : "收藏")
        }
    }

    /// 输入防抖 400ms 再发搜索请求。
    private func scheduleSearch(_ text: String) {
        searchTask?.cancel()
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2 else {
            results = []
            searchError = nil
            isSearching = false
            return
        }
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            isSearching = true
            searchError = nil
            do {
                results = try await viewModel.search(keyword: trimmed)
            } catch {
                if !Task.isCancelled {
                    searchError = "搜索失败：\(error.localizedDescription)"
                }
            }
            isSearching = false
        }
    }
}
