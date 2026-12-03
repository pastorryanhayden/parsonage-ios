import SwiftUI

private struct ShoppingList: Decodable, Identifiable {
    let id: Int
    let name: String
    let kind: String
    let items: [ShoppingItem]?
}

private struct ShoppingItem: Decodable, Identifiable {
    let id: Int
    let groceryItem: NamedRow
    let qty: Double?
    let unit: String?
    let note: String?
    let status: String
    var label: String {
        [qty?.formatted(), unit, groceryItem.name, note].compactMap { $0 }.joined(separator: " ")
    }
}

private struct StoreRun: Decodable {
    let either: [ShoppingItem]
    let sections: [Aisle]
    let inCart: [ShoppingItem]
    struct Aisle: Decodable, Identifiable {
        let section: NamedRow?
        let items: [ShoppingItem]
        var id: Int { section?.id ?? -1 }
    }
}

struct ShoppingView: View {
    let family: FamilyClient
    @State private var store: Int?
    @State private var revision = 0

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
                        AddItemRow(family: family, listID: groceries.id, store: selected > 0 ? selected : nil) { revision += 1 }
                    }
                }
                if selected == -1 {
                    Loaded(load: { () -> [ShoppingItem] in try await family.get("pantry-check") }) { items in
                        Section("Pantry check") {
                            if items.isEmpty { Text("Nothing to check.").foregroundStyle(.secondary) }
                            ForEach(items) { item in
                                HStack {
                                    Text(item.label)
                                    Spacer()
                                    SaveButton(title: "We’re out") {
                                        try await family.save("list-items/\(item.id)", "PATCH", ["status": "needed"])
                                        revision += 1
                                    }
                                }
                            }
                        }
                    }.id(revision)
                } else {
                    Loaded(load: { () -> StoreRun in try await family.get("stores/\(selected)/run") }) { run in
                        if run.either.isEmpty && run.sections.isEmpty && run.inCart.isEmpty {
                            Text("Nothing to get at this store.").foregroundStyle(.secondary)
                        }
                        if !run.either.isEmpty { Section("Which store?") { rows(run.either, store: selected) } }
                        ForEach(run.sections) { aisle in
                            Section(aisle.section?.name ?? "Unsorted") { rows(aisle.items, store: selected) }
                        }
                        if !run.inCart.isEmpty {
                            Section("In the cart") {
                                rows(run.inCart, store: selected)
                                SaveButton(title: "Finish shopping") {
                                    try await family.save("stores/\(selected)/run/finish", "POST")
                                    revision += 1
                                }
                            }
                        }
                    }.id("\(selected)-\(revision)")
                }
            }
        }
        .navigationTitle("Groceries")
        .toolbar { NavigationLink("All lists") { ListsView(family: family) } }
    }

    private func rows(_ items: [ShoppingItem], store: Int) -> some View {
        ForEach(items) { item in
            ItemToggle(family: family, item: item, store: store) { revision += 1 }
        }
    }
}

private struct ItemToggle: View {
    let family: FamilyClient
    let item: ShoppingItem
    let store: Int?
    let changed: () -> Void
    var body: some View {
        HStack {
            Image(systemName: item.status == "in_cart" ? "checkmark.circle.fill" : "circle").foregroundStyle(.secondary)
            SaveButton(title: item.label) {
                var fields = ["status": item.status == "in_cart" ? "needed" : "in_cart"]
                if let store { fields["store_id"] = String(store) }
                try await family.save("list-items/\(item.id)", "PATCH", fields)
                changed()
            }.strikethrough(item.status == "in_cart")
        }.accessibilityElement(children: .combine)
    }
}

private struct AddItemRow: View {
    let family: FamilyClient
    let listID: Int
    let store: Int?
    let changed: () -> Void
    @State private var name = ""
    var body: some View {
        HStack {
            TextField("Add an item", text: $name)
            SaveButton(title: "Add") {
                var fields = ["name": name]
                if let store { fields["store_id"] = String(store) }
                try await family.save("lists/\(listID)/items", "POST", fields)
                name = ""
                changed()
            }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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
    @State private var revision = 0
    var body: some View {
        Loaded(load: { () -> ShoppingList in try await family.get("lists/\(list.id)") }) { details in
            List {
                AddItemRow(family: family, listID: list.id, store: nil) { revision += 1 }
                ForEach(details.items ?? []) { item in
                    ItemToggle(family: family, item: item, store: nil) { revision += 1 }
                }
            }
        }.id(revision).navigationTitle(list.name)
    }
}
