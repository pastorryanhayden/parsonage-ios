import SwiftUI

struct RecipeEditor: View {
    let family: FamilyClient
    let id: Int?
    let changed: () -> Void
    @Environment(\.dismiss) var dismiss
    @State private var name: String
    @State private var notes: String
    @State private var servings: String
    @State private var source: String
    @State private var ingredients: [Ingredient]

    private struct Ingredient: Identifiable {
        let id = UUID()
        var name: String
        var quantity: String
        var unit: String
        var note: String
    }

    init(family: FamilyClient, id: Int?, recipe: RecipesView.RecipeDetails?, changed: @escaping () -> Void) {
        self.family = family
        self.id = id
        self.changed = changed
        _name = State(initialValue: recipe?.name ?? "")
        _notes = State(initialValue: recipe?.notes ?? "")
        _source = State(initialValue: recipe?.sourceUrl ?? "")
        _servings = State(initialValue: recipe?.servings.map(String.init) ?? "")
        _ingredients = State(initialValue: recipe?.ingredients.map {
            Ingredient(name: $0.groceryItem.name, quantity: $0.qty.map { String($0) } ?? "", unit: $0.unit ?? "", note: $0.note ?? "")
        } ?? [])
    }

    var body: some View {
        Form {
            Section("Recipe") {
                TextField("Name", text: $name)
                TextField("Servings", text: $servings).keyboardType(.numberPad)
                TextField("Source URL", text: $source).keyboardType(.URL).textInputAutocapitalization(.never)
            }
            Section("Ingredients") {
                ForEach($ingredients) { $item in
                    VStack(alignment: .leading) {
                        TextField("Ingredient", text: $item.name)
                        HStack {
                            TextField("Quantity", text: $item.quantity).keyboardType(.decimalPad)
                            TextField("Unit", text: $item.unit)
                        }
                        TextField("Ingredient note", text: $item.note)
                    }
                }.onDelete { ingredients.remove(atOffsets: $0) }
                Button("Add ingredient") { ingredients.append(Ingredient(name: "", quantity: "", unit: "", note: "")) }
            }
            Section("Directions and notes") { TextField("Directions", text: $notes, axis: .vertical).lineLimit(4...15) }
            SaveButton(title: "Save recipe") {
                let rows = ingredients.map { ["name": $0.name, "qty": $0.quantity, "unit": $0.unit, "note": $0.note] }
                let fields: [String: Any] = ["name": name, "servings": servings, "source_url": source, "notes": notes, "ingredients": rows]
                let data = try JSONSerialization.data(withJSONObject: fields)
                let _: ParsonageAPI.EmptyResponse = try await family.session.resource(id.map { "recipes/\($0)" } ?? "recipes", household: family.household,
                                                                                     method: id == nil ? "POST" : "PATCH", body: data)
                dismiss()
                changed()
            }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }.navigationTitle(id == nil ? "New recipe" : "Edit recipe")
        .toolbar { if id == nil { Button("Cancel") { dismiss() } } }
    }
}
