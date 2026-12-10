import SwiftUI

struct MealsView: View {
    let family: FamilyClient
    @State private var start: String?
    @State private var revision = 0
    @State private var edit: MealChoice?
    @State private var built = false

    var body: some View {
        // Full screen the first time the tab opens; moving between weeks
        // keeps the bar and shows a small spinner.
        Loaded(fullScreen: start == nil && revision == 0, load: { try await family.session.loadWeek(household: family.household, start: start) }) { week in
            List {
                DateNavigation(title: CalendarDates.date(week.start).map { CalendarDates.label($0, .dateTime.month(.wide).day()) } ?? week.start, previousLabel: "Previous week", nextLabel: "Next week",
                               previous: { move(week, -7) }, today: { start = nil }, next: { move(week, 7) })
                ForEach(week.days) { day in
                    Section(CalendarDates.date(day.date).map { CalendarDates.label($0, .dateTime.weekday(.wide).month(.abbreviated).day()) } ?? day.weekday) {
                        ForEach(FamilyWeek.Meal.Slot.allCases, id: \.rawValue) { slot in
                            let meal = day.meals.first { $0.meal == slot }
                            Button {
                                edit = MealChoice(date: day.date, slot: slot, meal: meal)
                            } label: {
                                HStack {
                                    Label(slot.rawValue.capitalized, systemImage: slot.symbol)
                                    Spacer()
                                    Text(meal?.title ?? "Plan meal").foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                SaveButton(title: "Build my grocery list") {
                    try await family.save("meal-plan/build-list", "POST", ["start": week.start, "end": week.end])
                    built = true
                }
            }
        }
        .id("\(start ?? "")-\(revision)")
        .navigationTitle("Meals")
        .toolbar { NavigationLink("Recipes") { RecipesView(family: family) } }
        .sheet(item: $edit) { choice in
            MealEditor(family: family, choice: choice) { edit = nil; revision += 1 }
        }
        .alert("Grocery list updated", isPresented: $built) { Button("OK") {} }
    }

    private func move(_ week: FamilyWeek, _ offset: Int) {
        if let date = CalendarDates.date(week.start) { start = CalendarDates.key(CalendarDates.add(offset, .day, to: date)) }
    }
}

private struct MealChoice: Identifiable {
    let date: String
    let slot: FamilyWeek.Meal.Slot
    let meal: FamilyWeek.Meal?
    var id: String { date + slot.rawValue }
}

private struct MealEditor: View {
    let family: FamilyClient
    let choice: MealChoice
    let done: () -> Void
    @Environment(\.dismiss) var dismiss
    @State private var kind: String
    @State private var note: String
    @State private var recipe: Int?
    @State private var servings: String

    init(family: FamilyClient, choice: MealChoice, done: @escaping () -> Void) {
        self.family = family
        self.choice = choice
        self.done = done
        _kind = State(initialValue: choice.meal?.recipe != nil ? "recipe" : choice.meal?.kind == "out" ? "out" : "text")
        _note = State(initialValue: choice.meal?.text ?? "")
        _recipe = State(initialValue: choice.meal?.recipe?.id)
        _servings = State(initialValue: choice.meal?.servings.map(String.init) ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(choice.date) {
                    Picker("Meal type", selection: $kind) {
                        Text("Note").tag("text")
                        Text("Recipe").tag("recipe")
                        Text("Eating out").tag("out")
                    }.pickerStyle(.segmented)
                    if kind == "recipe" {
                        Loaded(load: { () -> [NamedRow] in try await family.get("recipes") }) { rows in
                            NavigationLink {
                                MealRecipePicker(rows: rows, selection: $recipe)
                            } label: {
                                LabeledContent("Recipe", value: rows.first { $0.id == recipe }?.name ?? "Choose recipe")
                            }
                        }
                        TextField("Servings", text: $servings).keyboardType(.numberPad)
                    } else {
                        TextField(kind == "out" ? "Optional note" : "What’s planned?", text: $note)
                    }
                }
                SaveButton(title: "Save meal") {
                    var fields = ["meal": choice.slot.rawValue, "kind": kind == "out" ? "out" : "meal"]
                    if kind == "recipe", let recipe {
                        fields["recipe_id"] = String(recipe)
                        if !servings.isEmpty { fields["servings"] = servings }
                    } else { fields["text"] = note }
                    try await family.save("meal-plan/" + choice.date, "PUT", fields)
                    done()
                }.disabled(kind == "recipe" ? recipe == nil : kind == "text" && note.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .navigationTitle(choice.slot.rawValue.capitalized)
            .toolbar { Button("Cancel") { dismiss() } }
        }
    }
}

private struct MealRecipePicker: View {
    let rows: [NamedRow]
    @Binding var selection: Int?
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        let terms = query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let matches = rows.filter { row in terms.allSatisfy { row.name.localizedStandardContains($0) } }
        List(matches) { row in
            Button {
                selection = row.id
                dismiss()
            } label: {
                HStack {
                    Text(row.name).foregroundStyle(.primary)
                    Spacer()
                    if row.id == selection { Image(systemName: "checkmark") }
                }
                .contentShape(Rectangle())
            }
            .accessibilityAddTraits(row.id == selection ? .isSelected : [])
        }
        .overlay {
            if rows.isEmpty { ContentUnavailableView("No recipes yet", systemImage: "book") }
            else if matches.isEmpty { ContentUnavailableView.search(text: query) }
        }
        .navigationTitle("Choose recipe")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search recipes")
    }
}

struct RecipesView: View {
    let family: FamilyClient
    @State private var search = ""
    @State private var creating = false
    @State private var revision = 0
    var body: some View {
        Loaded(load: { () -> [NamedRow] in try await family.get("recipes") }) { rows in
            List(rows.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { row in
                NavigationLink(row.name) {
                    RecipeDetailView(family: family, id: row.id, name: row.name) { revision += 1 }
                }
            }
        }
        .id(revision)
        .navigationTitle("Recipes")
        .searchable(text: $search)
        .toolbar { Button("Add recipe", systemImage: "plus") { creating = true } }
        .sheet(isPresented: $creating) { NavigationStack { RecipeEditor(family: family, id: nil, recipe: nil) { revision += 1 } } }
    }

    struct RecipeDetails: Decodable {
        let name: String
        let notes: String?
        let sourceUrl: String?
        let servings: Int?
        let ingredients: [Ingredient]
        struct Ingredient: Decodable, Identifiable {
            let id: Int
            let groceryItem: NamedRow
            let qty: Double?
            let unit: String?
            let note: String?
        }
    }
}

/// One recipe: servings, ingredients, directions and a way to edit it. Opened
/// from the recipe box and from a grocery item that came from the recipe.
struct RecipeDetailView: View {
    let family: FamilyClient
    let id: Int
    let name: String
    var changed: () -> Void = {}
    @State private var revision = 0

    var body: some View {
        Loaded(load: { () -> RecipesView.RecipeDetails in try await family.get("recipes/\(id)") }) { recipe in
            List {
                if let servings = recipe.servings { LabeledContent("Servings", value: String(servings)) }
                if !recipe.ingredients.isEmpty {
                    Section("Ingredients") {
                        ForEach(recipe.ingredients) { item in
                            Text([item.qty?.formatted(), item.unit, item.groceryItem.name, item.note].compactMap { $0 }.joined(separator: " "))
                        }
                    }
                }
                if let notes = recipe.notes { Section("Directions and notes") { Text(notes).textSelection(.enabled) } }
                if let url = recipe.sourceUrl.flatMap(URL.init(string:)) { Link("Original recipe", destination: url) }
                NavigationLink("Edit recipe") {
                    RecipeEditor(family: family, id: id, recipe: recipe) {
                        revision += 1
                        changed()
                    }
                }
            }
        }
        .id(revision)
        .navigationTitle(name)
    }
}
