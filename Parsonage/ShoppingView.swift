import SwiftUI

private struct ShoppingList: Decodable, Identifiable {
    let id: Int
    let name: String
    let kind: String
    var items: [ShoppingItem]?
}

/// A planned recipe that put an item on the list, with the recipe's own wording for it.
struct RecipeRef: Decodable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let note: String?

    var label: String { note.map { "\(name) (\($0))" } ?? name }
}

struct ShoppingItem: Decodable, Identifiable, Sendable {
    let id: Int
    let groceryItem: NamedRow
    let qty: Double?
    let unit: String?
    let note: String?
    var status: String
    var storeId: Int?
    var recipes: [RecipeRef]?

    var inCart: Bool { status == "in_cart" }

    var label: String {
        [qty?.formatted(), unit, groceryItem.name, note].compactMap { $0 }.joined(separator: " ")
    }

    static func byName(_ a: ShoppingItem, _ b: ShoppingItem) -> Bool {
        a.groceryItem.name.localizedCaseInsensitiveCompare(b.groceryItem.name) == .orderedAscending
    }
}

/// One store's run. Checking an item off changes it where it is, so the list
/// never reloads (or jumps) under someone's thumb in the store.
struct StoreRun: Decodable, Sendable {
    var either: [ShoppingItem]
    var sections: [Aisle]
    var inCart: [ShoppingItem]

    struct Aisle: Decodable, Identifiable, Sendable {
        let section: NamedRow?
        var items: [ShoppingItem]
        var id: Int { section?.id ?? -1 }
    }

    private var everything: [ShoppingItem] { either + sections.flatMap(\.items) + inCart }
    var leftCount: Int { everything.filter { !$0.inCart }.count }
    var cartCount: Int { everything.filter(\.inCart).count }
    var isEmpty: Bool { either.isEmpty && sections.isEmpty && inCart.isEmpty }

    func item(_ id: Int) -> ShoppingItem? { everything.first { $0.id == id } }

    /// Changes one item wherever it sits, without moving it.
    mutating func update(_ id: Int, _ change: (inout ShoppingItem) -> Void) {
        for i in either.indices where either[i].id == id { change(&either[i]) }
        for s in sections.indices {
            for i in sections[s].items.indices where sections[s].items[i].id == id { change(&sections[s].items[i]) }
        }
        for i in inCart.indices where inCart[i].id == id { change(&inCart[i]) }
    }

    /// After a fresh load, puts items checked off on this trip back in the
    /// aisle they were in (the server lists them under "In the cart").
    mutating func keepInPlace(_ ids: Set<Int>, from old: StoreRun) {
        for id in ids {
            guard let index = inCart.firstIndex(where: { $0.id == id }) else { continue }
            let item = inCart[index]
            if old.either.contains(where: { $0.id == id }) {
                inCart.remove(at: index)
                Self.insert(item, into: &either)
            } else if let aisle = old.sections.first(where: { $0.items.contains { $0.id == id } }),
                      let target = sections.firstIndex(where: { $0.id == aisle.id }) {
                inCart.remove(at: index)
                Self.insert(item, into: &sections[target].items)
            }
        }
    }

    private static func insert(_ item: ShoppingItem, into items: inout [ShoppingItem]) {
        let at = items.firstIndex { ShoppingItem.byName(item, $0) } ?? items.endIndex
        items.insert(item, at: at)
    }
}

struct ShoppingView: View {
    let family: FamilyClient
    @State private var store: Int?
    @State private var run: StoreRun?
    @State private var runStore: Int?
    /// Items checked off on this trip, which stay crossed off where they are
    /// until a pull to refresh or Finish shopping tidies them away.
    @State private var checkedHere: Set<Int> = []
    @State private var pantry: [ShoppingItem]?
    @State private var loadError: String?
    @State private var saveError: String?
    @State private var recipe: RecipeRef?

    var body: some View {
        Loaded(load: { () -> ([NamedRow], [ShoppingList]) in
            async let stores: [NamedRow] = family.get("stores")
            async let lists: [ShoppingList] = family.get("lists")
            return try await (stores, lists)
        }) { stores, lists in
            let selected = store ?? stores.first?.id ?? -1
            List {
                Section {
                    Picker("Shopping at", selection: Binding(get: { selected }, set: { store = $0 })) {
                        ForEach(stores) { Text($0.name).tag($0.id) }
                        Text("Pantry check").tag(-1)
                    }
                    if let groceries = lists.first(where: { $0.kind == "groceries" }) {
                        AddItemRow(family: family, listID: groceries.id, store: selected > 0 ? selected : nil) {
                            await load(selected, keepingPlace: true)
                        }
                    }
                } footer: {
                    if selected > 0, runStore == selected, let run, !run.isEmpty {
                        Text("\(run.leftCount) left · \(run.cartCount) in the cart")
                    }
                }
                if let loadError {
                    Section {
                        Text(loadError).foregroundStyle(.secondary)
                        Button("Try again") { Task { await load(selected) } }
                    }
                }
                if selected == -1 {
                    pantrySection
                } else if runStore == selected, let run {
                    runSections(run, store: selected)
                } else if loadError == nil {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .refreshable { await load(selected) }
            .task(id: selected) {
                // Coming back to the tab keeps the list as it was; only a
                // different store (or the pantry check) loads fresh.
                if selected == -1 || runStore != selected { await load(selected) }
            }
        }
        .navigationTitle("Groceries")
        .toolbar { NavigationLink("All lists") { ListsView(family: family) } }
        .sheet(item: $recipe) { recipe in
            NavigationStack {
                RecipeDetailView(family: family, id: recipe.id, name: recipe.name)
                    .toolbar { Button("Done") { self.recipe = nil } }
            }
        }
        .alert("Couldn’t complete that change", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
            Button("OK") {}
        } message: { Text(saveError ?? "") }
    }

    @ViewBuilder private var pantrySection: some View {
        if let pantry {
            Section("Pantry check") {
                if pantry.isEmpty { Text("Nothing to check.").foregroundStyle(.secondary) }
                ForEach(pantry) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.label)
                            RecipeLine(recipes: item.recipes) { recipe = $0 }
                        }
                        Spacer()
                        SaveButton(title: "We’re out") {
                            try await family.save("list-items/\(item.id)", "PATCH", ["status": "needed"])
                            self.pantry?.removeAll { $0.id == item.id }
                            runStore = nil // the store run picks it up next time
                        }.buttonStyle(.borderless)
                    }
                }
            }
        } else if loadError == nil {
            ProgressView().frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private func runSections(_ run: StoreRun, store: Int) -> some View {
        if run.isEmpty {
            Text("Nothing to get at this store.").foregroundStyle(.secondary)
        }
        if !run.either.isEmpty {
            Section("Which store?") { rows(run.either, store: store) }
        }
        ForEach(run.sections) { aisle in
            Section(aisle.section?.name ?? "Unsorted") { rows(aisle.items, store: store) }
        }
        if !run.inCart.isEmpty {
            Section("In the cart") { rows(run.inCart, store: store) }
        }
        if run.cartCount > 0 {
            Section {
                SaveButton(title: "Finish shopping") {
                    try await family.save("stores/\(store)/run/finish", "POST")
                    await load(store)
                }
            } footer: {
                Text("Clears what’s in the cart at this store.")
            }
        }
    }

    private func rows(_ items: [ShoppingItem], store: Int) -> some View {
        ForEach(items) { item in
            ItemRow(item: item, toggle: { toggle(item.id, store: store) }, openRecipe: { recipe = $0 })
        }
    }

    /// Crosses the item off right where it is, then tells the server.
    private func toggle(_ id: Int, store: Int) {
        guard let before = run?.item(id) else { return }
        let status = before.inCart ? "needed" : "in_cart"
        run?.update(id) {
            $0.status = status
            $0.storeId = store
        }
        if status == "in_cart" { checkedHere.insert(id) }
        Task {
            do {
                try await family.save("list-items/\(id)", "PATCH", ["status": status, "store_id": String(store)])
            } catch {
                run?.update(id) {
                    $0.status = before.status
                    $0.storeId = before.storeId
                }
                saveError = error.localizedDescription
            }
        }
    }

    /// Loads without clearing what's on screen, so the list keeps its place.
    /// `keepingPlace` leaves this trip's checked items where they are (after
    /// adding an item); otherwise they move down to "In the cart".
    private func load(_ selected: Int, keepingPlace: Bool = false) async {
        do {
            if selected == -1 {
                let fresh: [ShoppingItem] = try await family.get("pantry-check")
                try Task.checkCancellation()
                pantry = fresh
            } else {
                var fresh: StoreRun = try await family.get("stores/\(selected)/run")
                try Task.checkCancellation()
                if keepingPlace, runStore == selected, let run {
                    fresh.keepInPlace(checkedHere, from: run)
                } else {
                    checkedHere = []
                }
                run = fresh
                runStore = selected
            }
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }
}

/// A grocery row: tap to cross it off. Items from planned recipes say which
/// recipe they're for, with a tap to open it.
private struct ItemRow: View {
    let item: ShoppingItem
    let toggle: () -> Void
    let openRecipe: (RecipeRef) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(action: toggle) {
                HStack {
                    Image(systemName: item.inCart ? "checkmark.circle.fill" : "circle")
                        .imageScale(.large)
                        .foregroundStyle(item.inCart ? Color.parsonageGreen : Color.secondary)
                    Text(item.label)
                        .strikethrough(item.inCart)
                        .foregroundStyle(item.inCart ? .secondary : .primary)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(item.inCart ? .isSelected : [])
            RecipeLine(recipes: item.recipes, open: openRecipe)
        }
        .sensoryFeedback(.selection, trigger: item.inCart)
    }
}

/// "For Tacos (shredded cheddar)": one recipe opens on a tap, several in a menu.
private struct RecipeLine: View {
    let recipes: [RecipeRef]?
    let open: (RecipeRef) -> Void

    var body: some View {
        if let recipes, let first = recipes.first {
            let title = "For " + recipes.map(\.label).joined(separator: ", ")
            Group {
                if recipes.count == 1 {
                    Button { open(first) } label: { Label(title, systemImage: "book") }
                        .accessibilityHint("Opens the recipe")
                } else {
                    Menu {
                        ForEach(recipes) { recipe in Button(recipe.label) { open(recipe) } }
                    } label: {
                        Label(title, systemImage: "book")
                    }
                    .accessibilityHint("Choose a recipe to open")
                }
            }
            .font(.footnote)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
            .buttonStyle(.borderless)
            .padding(.leading, 34) // lines up under the item name, past the check circle
        }
    }
}

private struct AddItemRow: View {
    let family: FamilyClient
    let listID: Int
    let store: Int?
    let changed: () async -> Void
    @State private var name = ""
    var body: some View {
        HStack {
            TextField("Add an item", text: $name)
            SaveButton(title: "Add") {
                var fields = ["name": name]
                if let store { fields["store_id"] = String(store) }
                try await family.save("lists/\(listID)/items", "POST", fields)
                name = ""
                await changed()
            }
            .buttonStyle(.borderless)
            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }
}

private struct ListsView: View {
    let family: FamilyClient
    @State private var revision = 0
    @State private var name = ""
    var body: some View {
        Loaded(load: { () -> [ShoppingList] in try await family.get("lists") }) { lists in
            List {
                ForEach(lists) { list in
                    NavigationLink(list.name) { ListDetails(family: family, list: list) }
                }
                Section("New list") {
                    TextField("List name", text: $name)
                    SaveButton(title: "Create list") {
                        try await family.save("lists", "POST", ["name": name])
                        name = ""
                        revision += 1
                    }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }.id(revision).navigationTitle("All lists")
    }
}

private struct ListDetails: View {
    let family: FamilyClient
    let list: ShoppingList
    @State private var items: [ShoppingItem]?
    @State private var loadError: String?
    @State private var saveError: String?
    @State private var recipe: RecipeRef?

    var body: some View {
        List {
            AddItemRow(family: family, listID: list.id, store: nil) { await load() }
            if let loadError {
                Text(loadError).foregroundStyle(.secondary)
            }
            if let items {
                ForEach(items) { item in
                    ItemRow(item: item, toggle: { toggle(item.id) }, openRecipe: { recipe = $0 })
                }
            } else if loadError == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .refreshable { await load() }
        .task { await load() }
        .navigationTitle(list.name)
        .sheet(item: $recipe) { recipe in
            NavigationStack {
                RecipeDetailView(family: family, id: recipe.id, name: recipe.name)
                    .toolbar { Button("Done") { self.recipe = nil } }
            }
        }
        .alert("Couldn’t complete that change", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
            Button("OK") {}
        } message: { Text(saveError ?? "") }
    }

    private func load() async {
        do {
            let details: ShoppingList = try await family.get("lists/\(list.id)")
            try Task.checkCancellation()
            items = details.items ?? []
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }

    private func toggle(_ id: Int) {
        guard let index = items?.firstIndex(where: { $0.id == id }), let before = items?[index] else { return }
        let status = before.inCart ? "needed" : "in_cart"
        items?[index].status = status
        Task {
            do {
                try await family.save("list-items/\(id)", "PATCH", ["status": status])
            } catch {
                if let at = items?.firstIndex(where: { $0.id == id }) { items?[at].status = before.status }
                saveError = error.localizedDescription
            }
        }
    }
}
